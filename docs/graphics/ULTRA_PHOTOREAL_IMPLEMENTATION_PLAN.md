# Ultra Photorealism Implementation Plan ("Ultra 2.0")

**Target Repository:** Heckle Golf Simulator (`Godot 4.7` / `C#` / `GDScript` / `JoltPhysics3D`)  
**Scope:** Independent Architectural Audit, Engine Migration Evaluation (`Godot 4.7` vs. `Unreal Engine 5.5+` vs. `Unity 6`), Multi-Tier Mobile/PC Scalability Strategy, and End-to-End AAA Photorealistic Graphics Implementation Roadmap.

---

## 1. Executive Summary & Strategic Verdict

### Why Competing Golf Simulators Look Dramatically More Realistic Today
Emerging and established PC golf simulators—**Infinite Tees** (UE5), **PurePlay** (UE5), **ShotForge** (UE5), **GSPro**, and **Muni Golf**—achieve substantially higher visual realism than Heckle Golf Simulator's current `Ultra` preset. However, a forensic audit of this repository reveals a critical architectural truth:

1. **None of those competitors run on low-end Android phones, iPhones, or base iPads.** They are desktop-only applications shipping 20–80 GB of 4K/8K photogrammetry textures, scanned 3D botanical trees, and offline-cooked course packages targeting dedicated desktop GPUs (`RTX 3060Ti` to `RTX 5090`).
2. **Roughly 80% of Heckle Golf Simulator's visual gap is caused by its Content, Asset, Terrain Resolution, and Material Pipeline—not Godot's core Vulkan/D3D12/Metal rasterizer.** The remaining **~20%** comes from missing next-gen lighting/post-processing passes (Global Illumination, Screen-Space Contact Shadows, GPU-compute multi-cut 3D turf, local Reflection Probes, volumetric cloud-shadow coupling, and temporal upscaling).
3. **Porting the current procedural pipeline as-is into Unreal Engine 5 or Unity 6 would *not* produce Infinite Tees visuals—and would break core product strengths:**
   - In **Unreal Engine 5**, **Nanite does not support runtime procedurally generated meshes** (`ProceduralMeshComponent` / `DynamicMeshComponent`), and **Software Lumen does not generate Mesh Distance Fields at runtime**. Heckle's signature feature—generating **6,800+ offline-cached and worldwide OpenStreetMap (OSM) courses dynamically at runtime** (`Courses/OsmMapLoader.cs`)—would bypass Nanite and break Software Lumen unless every course were pre-cooked offline on cloud servers into multi-gigabyte `.pak` files. Furthermore, UE5's baseline mobile memory floor (`4 GB+ RAM`) and `300–500 MB+` binary overhead would severely degrade low-end Android and older iOS devices.
   - In **Unity 6**, **URP (required for Android/iOS) and HDRP (required for AAA PC photorealism) cannot coexist or switch within a single project or runtime build**. Choosing All-URP leaves you with virtually the exact same Forward+ rendering ceiling as Godot 4.7 after spending 10–15 months rewriting `197,000` lines of GDScript and `152` UI scenes.

### Strategic Recommendation
**Do NOT rewrite the 250,000-line application in Unreal Engine 5 or Unity 6.**  
Instead, **keep Godot 4.7 as the unified cross-platform core** (preserving 100% of Low/Medium Android & iOS support, BLE launch monitors, MediaPipe cameras, Career Mode, and Firebase multiplayer) and **re-architect `Ultra` into a dedicated Desktop Forward+ / Vulkan Compute & Photogrammetry Pipeline ("Ultra 2.0") backed by an On-Demand Downloadable `ultra_photoreal_pack.pck` (3–6 GB, Desktop Only)**.

If, after completing Ultra 2.0, you ever want hardware path-traced Lumen/Nanite for flagship `RTX 4080/5090` Windows showroom rigs, **Section 3.4** outlines an optional **Hybrid Split-Process Companion Viewport** (driving a lightweight UE5 renderer slave over localhost IPC from Godot) that avoids rewriting a single line of UI, Career, Multiplayer, Physics, or Launch Monitor code.

---

## 2. Forensic Audit: Root Causes Preventing Photorealism Today

An unbiased audit of the repository identified **seven concrete technical bottlenecks** that explain why current `Ultra` screenshots look procedural and stylized rather than photographic:

### 2.1 Coarse Terrain Geometry & Blurry Splatmaps (`Courses/OsmMapLoader.cs`)
- **2.0m–2.5m Vertex Spacing Ceiling:** `OsmMapLoader.cs` (lines 4028–4031) builds a single static, non-LOD `ArrayMesh` (`UnifiedTerrain`) with `cellSize = 2.0f` capped at `maxSubdiv = 600`. Across a standard 1,500m × 1,500m 18-hole property, vertex spacing hits **`2.5 meters`**. At `2.5m` per vertex, terrain geometry physically cannot represent crisp `12–25 cm` bunker lips, elevated tee crowns, subtle green micro-tiers, drainage swales, or cart-path curbs. Consequently, bunkers (`HighFidelityBunkers` / `UltraBunkers`) are overlaid as thin floating skirts that flatten into beige paper cutouts from 100+ yards away.
- **Meter-Scale Blurry Splat Transitions:** `GenerateSplatMap()` (`OsmMapLoader.cs`, lines 10752–10762) bakes a single `2048×2048` RGBA8 texture across the entire course (`~0.75m–1.0m` per texel) with `blendRadius = 3.0f` meters! Secondary Ultra masks (`ultra_rough_map` and `ultra_shoreline_map` in `UltraCourseEnhancer`) run at **`384×384` (`~4.0 meters` per texel)**. Real golf courses have **razor-sharp `1–3 cm` mower-cut boundaries** between green, collar, apron, fairway, first cut, and deep rough—never a 3-meter airbrushed gradient.
- **Unused Clipmap Terrain Engine:** `Terrain3D` v1.0.1 (`addons/terrain_3d`)—a high-performance C++ GDExtension GPU clipmap terrain system—is enabled in `project.godot` (line 74), yet **0% of generated OSM courses use it**.

### 2.2 Zero Photogrammetry / 3D Scanned Art Assets
- **Only One 3D Model in `assets/models/`:** Outside of the low-poly `addons/shapespark-low-poly-exterior-plants` pack, `assets/models/balls/golf_ball.glb` is literally the **only `.glb`/`.fbx` 3D model in the entire repository**.
- **1K Generic Base Textures:** `Courses/Environments/download_assets.ps1` downloads six generic `1024×1024` (`1K-PNG`) textures from AmbientCG (`Grass001`, `Grass002`, `Grass004`, `Ground054`, `Bark001`, `Foliage001`). At 1.65m eye height on a 4K projector, 1K ground textures lack micro-blade parallax, soil thatch cavity detail, silica sand crystal specular, and authentic golf agronomy variation.
- **Low-Poly Procedural Tube+Card Trees:** `UltraTreeMeshLibrary` (`HighFidelity/Foliage/ultra_tree_mesh_library.gd`, lines 10–12) generates runtime procedural trees via `CosmoTreeGen` at **`2,800–4,500` triangles per tree** using smooth tubular trunks and large flat alpha-tested sprig quads. By comparison, UE5 golf simulators use **botanical 3D scanned / SpeedTree assets** with **`50,000–150,000` triangles at LOD0** (photogrammetry root flares, displaced scanned bark, 3D interior deadwood/twigs, small bent 3D leaf clusters) transitioning smoothly to **hemi-octahedral 3D impostors** at `200m+` (note: `addons/cosmo_tree_gen/shaders/impostor_octahedral.gdshader` already exists in the repo but is completely unused in course rendering!).
- **Primitive `BoxMesh` Architecture & Props:** Driving range bays (`Courses/Range/driving_range_bays.gd`), tee box markers (`teebox_marker_builder.gd`), and course buildings/clubhouses (`CreateBuildingFeature`) are constructed out of solid-color `BoxMesh` and `CylinderMesh` primitives without UV-unwrapped weathered PBR materials, ambient occlusion baking, or bevels.

### 2.3 Flat Fairways/Tees, Sparse CPU Grass & Painted Mowing Stripes
- **Zero 3D Grass on Tees, Fairways, Collars, or Fringes:** `UltraFidelityGrass` (`HighFidelity/Foliage/ultra_fidelity_grass.gd`) spawns 3D blades *only* in rough and fescue. At address, **70%+ of the lower viewport is tee box or fairway**, rendered as completely flat triangles where the golf ball sits like a marble on a green pool table rather than nestling into dense `10–14 mm` turf fibers.
- **Order-of-Magnitude Turf Density Deficit:** `HERO_ROUGH_COUNT = 2400` instances across a `9.5m` radius (`283 m²`) yields **`~8.5` tufts/m²** built on the CPU. Real rough contains `50,000+` blades/m², and modern AAA golf renderers generate **2,000,000 to 8,000,000+ GPU-compute-instanced blades** per frame with GPU frustum/Hi-Z occlusion culling at `0.0 ms` CPU cost.
- **Albedo-Painted Mowing Stripes & Neon Chlorophyll Palette:** `terrain_splat_ultra.gdshader` simulates mowing stripes by multiplying diffuse green albedo light/dark. In real optics, golf mowing stripes are **view- and sun-angle-dependent anisotropic reflections** caused by rollers bending grass blades toward or away from the camera (blades bent away expose specular cuticles; blades bent toward expose shadowed thatch tips and subsurface scattering). Combined with missing macro dry/wet soil variation, this produces an artificial "radioactive monochrome green" appearance.
- **No Real-Time Divots or Lie Compression:** Striking an iron or bunker shot leaves no displaced 3D divot scar, soil exposure, or dynamic blade parting around the resting ball.

### 2.4 Driving Range & Practice Modes Excluded from Ultra
- `MobilePerformance.is_ultra_course_scene()` (`Utils/mobile_performance.gd`, lines 272–296) returns **`false`** for the **Driving Range**, **Putting Practice**, **Chipping**, **Closest to Pin**, **Loft Control**, **Shape Practice**, and **Training Arena**.
- As a result, the Driving Range—where simulator users spend over half their sessions and form their immediate visual impression—runs without 3D grass, without HDRI sky lighting, with untextured `BoxMesh` bay dividers, and with a **2D cylindrical PNG image (`mountain_backdrop_seamless.png`)** stretched across the horizon!

### 2.5 Lighting, Global Illumination & Contact Shadow Deficits
- **macOS Forced onto Mobile Renderer:** `project.godot` line 107 sets `renderer/rendering_method.macos="mobile"`. Because Godot's `mobile` renderer disables **SSAO, SSIL, SSR, SDFGI, and Volumetric Fog** at the engine level, Apple Silicon Macs (`M1 Pro` through `M4 Max`) are silently locked out of Forward+ desktop lighting effects even when `High` or `Ultra` is selected!
- **Zero True Global Illumination or Local Reflection Probes:** `HighFidelityLighting` (`HighFidelity/Lighting/high_fidelity_lighting.gd`, line 334) sets `env.sdfgi_enabled = false` in both High and Ultra, relying on uniform sky ambient (`ambient_light_energy = 0.44`) + `4.5m` screen-space `SSIL`. Screen-space GI cannot see off-screen tree canopies or sky occlusion, leaving forest interiors, tree trunks, and shaded slopes flatly lit. No per-hole `ReflectionProbe`s exist, so water and glossy surfaces reflect generic sky averages rather than local surroundings.
- **Missing Sub-5cm Contact Shadows:** `DirectionalLight3D` covers `540m` across 4 shadow splits (`shadow_bias = 0.014`, `shadow_normal_bias = 1.15`). Shadow bias erases all shadows smaller than `~4–5 cm`—meaning **golf balls on grass, tee pegs, individual grass blades, bunker sand rake ridges, and shoe/mat edges cast zero contact shadow**, causing objects to visually "float."
- **Decoupled Static Sky vs. Fake Cloud Shadows:** On clear daytime courses, `HighFidelityLighting` swaps `Sky3D` for a single static panorama (`partly_cloudy_puresky.hdr`), while `terrain_splat_ultra.gdshader` scrolls procedural 2D `gnoise` cloud shadows unrelated to actual sky cloud positions or time-of-day atmospheric transmittance.

### 2.6 Blurry TAA + Bilinear Scaling & Missing Filter Defaults
- `HighFidelityLighting.apply_ultra()` (lines 100–112) simultaneously enables Godot's native `viewport.use_taa = true` **and** `viewport.msaa_3d = Viewport.MSAA_2X` with `SCALING_3D_MODE_BILINEAR`. Native Godot TAA without motion-adaptive sharpening smears wind-animated foliage and fine grass blades into blurry cotton, while `MSAA_2X` adds resolve cost without fixing shader aliasing. Godot 4.7's built-in **AMD FSR 2.2 (`SCALING_3D_MODE_FSR2`)** temporal upscaler + RCAS sharpening is completely unused.
- `project.godot` omits `16x` default anisotropic texture filtering (causing oblique fairway/green textures to blur past `15m`) and omits hardware debanding (`use_debanding = true`).

---

## 3. Unbiased Engine Evaluation: Godot 4.7 vs. Unreal Engine 5 vs. Unity 6

### 3.1 Existing Codebase Inventory (Migration Cost Baseline)

| Subsystem | Files | Lines of Code (LOC) | Languages / Tech | Porting Complexity |
| :--- | ---: | ---: | :--- | :--- |
| `Courses/` (incl. `OsmMapLoader.cs`, `course_play.gd`, `range.gd`, 5 Minigames, Training) | 64 | 62,094 | C# (`15.3k`), GDScript (`46.8k`) | **Extreme** (6,871 cached `.gz` courses + runtime scene compiler) |
| `UI/` (Career Hub, Multiplayer, Pop-Out Multi-Monitor HUD, Cameras, Menus) | 81 + 152 `.tscn` | 53,037 (+18,422 scene lines) | GDScript + Godot `Control` / OS Subwindows | **Extreme** (Complete UI & multi-window rewrite) |
| `Utils/` (Career Sim, Firebase Auth/Firestore/RTDB, Stats, AI, Settings) | 59 | 32,184 | GDScript | **High** |
| `addons/launch_monitors/` + `square_camera_feed` | 48+ | 18,099 | C# (WinRT, CoreBluetooth ObjC, Android JNI, BlueZ) | **High** (UE5 has no official mobile+PC C# runtime) |
| `tests/` (Automated Unit & Visual Verification Suite) | 221 | 34,452 | GDScript / C# | **High** |
| `HighFidelity/` + `Courses/Environments/shaders/` | 56 | 18,753 | GDScript + `.gdshader` | **Medium** (Target of graphics overhaul anyway) |
| `Player/` + `addons/openfairway/` + `addons/announcer/` | 29 | 9,347 | GDScript + C# + JoltPhysics3D | **Medium** |
| `scripts/` + `web/` + `functions/` | 36 | 18,041 | Python, PowerShell, JS | **Low** (Engine-agnostic tooling/cloud) |
| **Total Active Repository** | **594+ code files** | **~246,000+ LOC** | **79% GDScript, 15% C#, 6% Shaders/Tools** | **14–24 Engineer-Months for Full Rewrite** |

### 3.2 Head-to-Head Engine Matrix

| Requirement / Dimension | Stay on Godot 4.7 ("Ultra 2.0" Forward+ / Vulkan Compute + HD `.pck`) | Switch to Unreal Engine 5.5 / 5.6 | Switch to Unity 6 (`6000.x`) |
| :--- | :--- | :--- | :--- |
| **AAA Ultra Photorealism Ceiling (PC)** | **9.0 / 10** — Requires custom Vulkan compute grass, contact-shadow `CompositorEffect`, scanned 4K/glTF `.pck`, and SDFGI/HDDAGI + probes. | **10 / 10** — Industry-leading *if* courses are pre-cooked for Nanite/Lumen/VSM, or **8.5 / 10** on raw runtime procedural meshes without HWRT. | **7.5 / 10 (All-URP)** or **9.5 / 10 (HDRP)** — *Cannot* ship URP + HDRP in one project/build! |
| **Runtime Procedural 6,800+ OSM Courses** | **Native & Fast** — Full control over runtime mesh/Terrain3D clipmaps, SDF splats, & `RenderingDevice` buffers on all platforms. | **Major Architectural Conflict** — **Nanite & Software Lumen do NOT work on runtime `ProceduralMeshComponent` / `DynamicMeshComponent`**. Requires Hardware RT or server-side UE Editor cooking farm. | **Good in C#**, but Unity Adaptive Probe Volumes (APV) GI cannot bake offline for runtime-generated OSM courses. |
| **Low-End Android & iPhone/iPad (`Low`/`Med`)** | **10 / 10** — `<150 MB` base binary, runs smoothly on `3 GB RAM` phones at 60 FPS using Godot Mobile renderer + ASTC/ETC2. | **4 / 10** — `300–500 MB+` baseline binary, `4 GB+ RAM` minimum to avoid OS OOM kills, PSO stutter & rapid thermal throttling on budget phones. | **8.5 / 10 (URP)** — Strong mobile runtime, **0 / 10 (HDRP)** — HDRP does not run on Android/iOS at all. |
| **Average PC (`High` Preset: RTX 2060 / 3060)** | **9.5 / 10** — Smooth 60–120 FPS at 1080p–1440p with Forward+ & FSR 2.2. | **6.5 / 10** — Heavy VRAM & shader overhead; Lumen/VSM frequently drop mid-range GPUs below 60 FPS without aggressive TSR upscaling. | **8.5 / 10** — Good performance in URP Forward+. |
| **Multi-Monitor Pop-Out OS Windows & HUD** | **Already Built & Shipping** (`window/subwindows/embed_subwindows=false`). | Requires custom Slate multi-window C++ plugin; UMG struggles outside primary game viewport. | Limited multi-window UI Toolkit support across OSes. |
| **Native C# BLE GATT & MediaPipe Plugins** | **Already Built & Shipping** across Windows, macOS, Linux, Android, iOS. | Rewrite `37,000` LOC of C# into C++ + rebuild Android UPL/JNI & Apple Objective-C++ bridges. | Reuse ~70% of C#, rewrite `197,000` LOC of GDScript + `152` UI scenes. |
| **Licensing & Open-Source Compatibility** | **100% Free & MIT Open-Source** (matches repo `LICENSE`). | 5% gross royalty above $1M USD; incompatible with pure MIT redistribution. | Per-seat Pro licensing tiers above revenue thresholds; proprietary runtime. |
| **Time to Ship Photorealistic Ultra** | **3–5 Months** (100% of effort goes directly into visual quality & assets). | **16–24 Months** (12+ months spent just reaching feature parity before surpassing current features). | **12–18 Months** (split-project maintenance nightmare between Mobile URP & PC HDRP). |

### 3.3 Verdict on Engine Choice
1. **Unity 6 is eliminated immediately:** Because Unity cannot switch between URP (mobile) and HDRP (AAA desktop) in a single project, migrating to Unity 6 either forces you into **All-URP** (gaining zero rendering capability over Godot 4.7 Forward+ after a year of rewriting GDScript) or forces you to maintain **two incompatible Unity repositories** (doubling maintenance forever).
2. **A full Unreal Engine 5 port is the wrong engineering trade-off:** Rewriting `246,000+` LOC would freeze product velocity for 1.5–2 years, cripple low-end Android/iOS compatibility, and still hit UE5's hard limitation where Nanite and Software Lumen fail on runtime-generated OSM `DynamicMeshComponent` courses unless you build and pay for a cloud course-cooking farm.
3. **Godot 4.7 Forward+ + `RenderingDevice` Vulkan/D3D12/Metal Compute + Downloadable Photogrammetry `.pck` is the optimal primary architecture:** Godot 4.7 provides low-level **Vulkan/D3D12/Metal compute shaders (`RenderingDevice`)**, custom render-graph injection (**`CompositorEffect`**), **`Terrain3D` C++ clipmaps**, **AMD FSR 2.2**, **`AreaLight3D`**, and **native HDR display output**. Combined with real 4K photogrammetry materials and scanned 3D botanical trees delivered via a desktop-only `.pck` DLC, Godot 4.7 can close **90–95% of the visual gap** with UE5 competitors in a fraction of the time while keeping low-end mobile untouched.

### 3.4 Optional Escape Hatch: Phase 6 Hybrid UE5 "RTX Cinema Viewport" Companion (Windows Only)
If, after shipping Ultra 2.0 in Godot 4.7, you want **100% hardware ray-traced UE5 Lumen + Path-Traced reflections** for commercial simulator bays running `RTX 4080 / 5090` Windows PCs:
- **Do not port the app.** Keep Godot running all game state, OpenFairway physics, BLE launch monitors, Career, Multiplayer, Audio/Announcer, and multi-monitor pop-out HUD windows.
- Build a standalone **5,000-LOC UE5 "Headless-Controlled Viewport Slave"** on Windows that receives course geometry/assets, live camera matrices, wind/time-of-day, and ball coordinates at `120–240 Hz` over localhost shared memory (`MemoryMappedFile` / UDP), rendering only the 3D world via Hardware Ray-Traced Lumen while Godot composites the crisp broadcast HUD overlay.

---

## 4. Multi-Tier Scalability Architecture (Low-End Mobile to AAA PC)

To guarantee **zero regression on low-end Android (`3–4 GB RAM`) and iPhone/iPad** while removing every mobile ceiling from **PC/Mac Ultra**, rendering and asset delivery must decouple cleanly across four hardware tiers:

```
┌─────────────────────────────────────────────────────────────────────────────────────┐
│                     BASE INSTALLER (< 150 MB APK / IPA / EXE)                       │
│  • Core Game, UI, Career, Multiplayer, OpenFairway, BLE Drivers, 6,800+ OSM Cache  │
│  • ASTC/ETC2 (Mobile) & BC7 (PC) Base Textures (512px–1K), Low-Poly & Mid-Poly LODs │
└───────────────────┬─────────────────────────────────────────────┬───────────────────┘
                    │                                             │
        [Android / iOS / Budget PC]                     [Desktop PC / Apple Silicon M-Pro+]
                    │                                             │
     ┌──────────────┴──────────────┐               ┌──────────────┴──────────────────┐
     ▼                             ▼               ▼                                 ▼
┌──────────┐                 ┌──────────┐    ┌──────────┐               ┌─────────────────────────┐
│   LOW    │                 │  MEDIUM  │    │   HIGH   │               │       ULTRA 2.0         │
│  Mobile  │                 │  Mobile/ │    │ Forward+ │               │ Forward+ + Vulkan Comp. │
│ Renderer │                 │   iGPU   │    │  Desktop │               │ + On-Demand HD DLC .pck │
└──────────┘                 └──────────┘    └──────────┘               └─────────────────────────┘
```

### 4.1 Four-Tier Technical Specification Matrix

| Pipeline Feature | `Low` (Budget Android / iPhone / Old iPad) | `Medium` (Flagship Mobile / Tablet / Laptop iGPU) | `High` (Average Gaming PC: RTX 2060 / 3060 / RX 6600) | `Ultra 2.0` (AAA Sim PC: RTX 3070 / 4070 / 5080+ / M3 Max) |
| :--- | :--- | :--- | :--- | :--- |
| **Godot Renderer** | `mobile` (Vulkan / Metal) | `mobile` (Mobile OS) / `forward_plus` (Desktop) | `forward_plus` (Vulkan / D3D12 / Metal) | `forward_plus` + `CompositorEffect` + `RenderingDevice` Compute |
| **Asset Source** | Base APK/IPA (`512px` ASTC/ETC2) | Base App (`1K` ASTC / BC7) | Base App (`1K–2K` BC7/BC5) | **Mounted `ultra_photoreal_pack.pck` (`4K` BC7/BC5 + Scanned glTFs)** |
| **Upscaling / AA** | `0.80x` Bilinear, No AA | `1.0x` FXAA / `2x` MSAA | **FSR 2.2 Quality (`0.77x` -> 1080p/1440p)** | **FSR 2.2 / DLSS / XeSS / MetalFX (`0.75x–1.0x` -> 1440p/4K + RCAS)** |
| **Terrain Geometry** | Static `5.0m` grid (`maxSubdiv 250`) | Static `2.0m` grid (`maxSubdiv 600`) | Adaptive / Clipmap (`0.5m` near, `2m` far) | **GPU Clipmap / Adaptive LiDAR (`0.15m` greens/bunkers/tees + POM)** |
| **Agronomy Splatting** | `1024²` stipple shader | `2048²` RGBA splat | `4096²` SDF splat + anisotropic turf BRDF | **`4096²` Global SDF + `2cm/px` Local Clipmap + Aerial Orthophoto Tint** |
| **Bunkers** | Flat splatmap sand | Basic 3D recessed mesh | Carved terrain basin + beveled sod lip | **Sub-decimeter Carved 3D Basin + Tessellated/POM Raked Sand + Lip Turf** |
| **3D Grass Blades** | Disabled (`0` blades) | Shoreline reeds only | GPU Instanced Rough & Fescue (`~150k` blades) | **GPU Compute Multi-Cut Turf: Tees, Fairways, Collars, Rough, Fescue (`2M–6M` blades) + Dynamic Divots & Lie Compression** |
| **Trees & Foliage** | Sparse low-poly (`1/3` density) | Procedural `1.5k`-tri MultiMesh | Botanical `15k`-tri LOD1 + Octahedral Impostors | **Scanned Botanical glTFs (`60k–120k` LOD0 -> LOD1/2 -> 3D Octahedral Impostors for `40,000+` forest trees)** |
| **Global Illumination** | Sky ambient flat fill | Sky IBL (`128` radiance) | Sky IBL (`256`) + SSAO + Canopy AO Map | **Canopy Bent-Normal GI + SSIL + Per-Hole `ReflectionProbe`s + Optional SDFGI/HDDAGI ("Ultra+ GI")** |
| **Shadows** | 2-split `1024` ortho | 4-split `2048` soft | 4-split `4096` PCSS + Contact Shadows (`12` steps) | **4-Split `8192` PCSS + `24`-Step Screen-Space Contact Shadows + Projected Cloud Shadows** |
| **Sky & Atmosphere** | Baked procedural sky | Dynamic `Sky3D` | Dynamic `Sky3D` + Depth Aerial Haze | **Volumetric Raymarched 3D Clouds (or 16K Calibrated HDRI Suite) + Low-Density Volumetric Mie Fog** |
| **Water** | Simple color/Fresnel | Normal-mapped + Fresnel | SSR (`32` steps) + Beer-Lambert absorption | **Local `ReflectionProbe` + Hi-Z SSR + Refraction Caustics + Shore Wetness & Lapping Foam** |
| **VRAM / RAM Budget** | `< 450 MB` VRAM / `< 1.4 GB` RAM | `< 1.2 GB` VRAM / `< 2.5 GB` RAM | `< 3.8 GB` VRAM / `< 6 GB` RAM | **`5.5 – 9.5 GB` VRAM / `16 GB+` System RAM** |
| **Frame-Time Target** | `16.6 ms` (60 FPS @ 720p–1080p) | `16.6 ms` (60 FPS @ 1080p) | `16.6 ms` (60+ FPS @ 1080p–1440p) | **`16.6 ms` (60+ FPS @ 1440p–4K Upscaled)** |

---

## 5. Seven-Workstream Technical Implementation Plan

### Workstream 1: Renderer Foundation, Temporal Upscaling, Physical Camera & HD Asset Pack DLC
**Goal:** Eliminate immediate engine-level handicaps (macOS mobile lock, TAA blur, 4x anisotropy, neon color grading) and establish zero-bloat desktop HD asset streaming.

1. **Fix `project.godot` & Platform Renderer Routing:**
   - Change `renderer/rendering_method.macos="mobile"` to `renderer/rendering_method.macos="forward_plus"` in `project.godot` so Apple Silicon Macs unlock full Forward+ compute, SSAO, SSIL, SSR, and Volumetric Fog (keep `.mobile="mobile"` strictly for Android and iOS).
   - Set `rendering/textures/default_filters/anisotropic_filtering_level=4` (`16x` hardware anisotropy) on desktop and `rendering/anti_aliasing/quality/use_debanding=true`.
   - Enable optional `rendering/viewport/hdr_2d` / Godot 4.7 native **HDR Display Output** toggle in Graphics Settings for HDR10 monitors and 4K laser projectors.
2. **Replace Blurry TAA + MSAA_2X with FSR 2.2 & Vendor Upscalers (`HighFidelity/Lighting/high_fidelity_lighting.gd`):**
   - Disable simultaneous `use_taa = true` + `MSAA_2X` + `SCALING_3D_MODE_BILINEAR`.
   - Configure `viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2` with user-selectable presets in Settings (`Native AA 100%`, `Quality 77%`, `Balanced 67%`, `Performance 59%`) and `fsr_sharpness = 0.25–0.40` (eliminating temporal ghosting on swaying grass and sharp alpha-tested needles).
   - Integrate optional GDExtension upscaler backend (NVIDIA **DLSS 3.7** / Intel **XeSS** / Apple **MetalFX Temporal**) when supported hardware is detected, falling back cleanly to native Godot FSR 2.2.
3. **Physical Camera & PGA Tour Broadcast Color Science:**
   - Migrate Ultra cameras from `CameraAttributesPractical` to **`CameraAttributesPhysical`** with realistic golf broadcast lens parameters (`35mm–50mm` equivalent address focal length, `f/5.6` aperture, `EV100` auto-exposure bounded between `11.5` and `15.0` so sunlit white silica bunkers and clouds never blow out while deep pine shadows remain naturally exposed).
   - Enable subtle physical bokeh Depth-of-Field *only* on close-up ball-lie inspection, impact replays, and TV broadcast celebration cameras (never blurring yardage/pin clarity during address).
   - Replace the current high-saturation green palette with a **Color-Checker Calibrated AgX Broadcast Golf 3D LUT** (`33×33×33` `.cube` / `Texture3D`): shifts artificial lime-green (`hue ~115°`) toward authentic natural chlorophyll olive-emerald (`hue ~88°–104°`, desaturated highlights, cool sky-tinted shadow toe).
4. **On-Demand `UltraPhotorealPackManager` (`Utils/DLC/ultra_pack_manager.gd`):**
   - Build a clean in-app downloader (hosted on Cloudflare R2 / Firebase Storage / GitHub Releases) that fetches and verifies `ultra_photoreal_pack.pck` (`~3.5–5.5 GB`) when a desktop user selects `Ultra` for the first time.
   - Mount dynamically via `ProjectSettings.load_resource_pack("user://dlc/ultra_photoreal_pack.pck", false)` exposing `res://UltraAssets/...` without adding a single byte to Android `.aab`, iOS `.ipa`, or base Windows/Mac/Linux downloads.

---

### Workstream 2: Sub-Decimeter LiDAR Terrain, Carved 3D Bunkers & Dual-Resolution SDF Agronomy Splatting
**Goal:** Replace `2.5m` blocky terrain meshes and `1m–4m/texel` blurry splatmaps with razor-sharp golf architecture and authentic micro-topography.

1. **High-Resolution LiDAR & Micro-Topography Ingestion (`Courses/OsmMapLoader.cs`, `scripts/tools/course_assets_cache.py`):**
   - Upgrade elevation fetching for Ultra course builds:
     - **United States:** Query **USGS 3DEP 1-Meter DEM / LiDAR** (`3DEPElevation` WCS/ImageServer at native `1.0m/px` resolution across the full course bounding box rather than downsampled grids).
     - **International:** Add open national LiDAR endpoints where available (**UK DEFRA 1m DSM/DTM**, **EU Sonny / IGN France / PDOK Netherlands 0.5m–1m**, **Canada HRDEM 1m**, **Australia ELVIS 1m**), falling back to Copernicus GLO-30 + **Procedural Golf Architecture Micro-Sculpting** when only 30m satellite DEM exists.
   - **Procedural Golf Architecture Micro-Sculpting (for non-LiDAR courses & sub-meter refinement):**
     - **Tee Boxes:** Laser-level tabletop plateau (`+10 to +25 cm` crown) with crisp `35°` mown sod banks.
     - **Greens & Surrounds:** Smooth C2 biharmonic spline surface interpolation with realistic `1%–3.5%` championship putting contours, subtle false fronts, and collar collection swales.
     - **Bunkers:** Carve true concave basins **`0.35m to 1.6m` directly below the surrounding terrain surface** (sloped up toward the green-side face so sand flashes visibly toward the tee/fairway camera, exactly like real golf course architecture!).
     - **Water Hazards:** Carve continuous sloped pond banks (`-0.25m` at water edge down to `-1.8m` basin floor) so Beer-Lambert water depth refraction and shoreline wetness work naturally against real underwater terrain geometry.
2. **GPU Clipmap / Adaptive CDLOD Terrain Mesh (`Terrain3D` or Custom Quadtree CDLOD):**
   - Replace the monolithic `600×600` `UnifiedTerrain` `ArrayMesh` on Ultra with **`Terrain3D` clipmap regions** (or an adaptive quadtree CDLOD mesh with crack-free skirt stitching):
     - **`0.15m – 0.25m` vertex resolution** within `60m` of the camera and around all greens, bunkers, and tee boxes.
     - **`0.5m` vertex resolution** across active hole fairways.
     - **`2.0m – 8.0m` vertex resolution** across distant adjacent holes and `3,000m` outer LiDAR terrain surroundings.
   - Keep `JoltPhysics3D` `HeightMapShape3D` / localized high-res green & bunker trimesh colliders synchronized 1:1 so putting break and bunker lip rebounds match the sub-decimeter visual surface.
3. **Signed Distance Field (SDF) Vector-Sharp Agronomy Map + Satellite Orthophoto Macro-Tint:**
   - Replace the `2048×2048` (`3m` blurry feather) RGBA splatmap with:
     1. **`4096×4096` Multi-Channel Signed Distance Field (SDF) Agronomy Texture (`RG16F` / dual `BC5`)** + **Per-Hole `2048×2048` High-Res Local Agronomy Clipmap (`~2–4 cm/texel`)**: Because bilinear hardware interpolation of a Signed Distance Field preserves crisp contour thresholds (`smoothstep(-0.015, +0.015, sdf_dist)`), green → fringe (`45 cm` band) → apron → fairway → first-cut (`1.8m` band) → intermediate rough → native fescue boundaries become **razor-sharp down to `2 cm`** at any zoom angle with subtle high-frequency turf-blade noise edge breakup!
     2. **De-Lighted Aerial/Satellite Orthophoto Macro-Albedo Map (`2048×2048` BC7):** Sample and normalize real-world aerial imagery (removing baked tree shadows via chroma/luminance filtering) to inject **15%–28% subtle real-world agronomy macro-variation** (sandy dry ridges, lush low-lying drainage swales, worn cart turnarounds) across the entire property.

---

### Workstream 3: 4K Scanned Golf PBR Material Library & Anisotropic Fiber Turf BRDF
**Goal:** Eliminate plastic/painted diffuse turf and 1K generic textures in favor of physical grass-blade optics and scanned 4K golf surfaces.

1. **4K Scanned Golf Surface Material Suite (Shipped in `ultra_photoreal_pack.pck`):**
   - Author/license 12 golf-specific `4096×4096` PBR material sets (`Albedo` BC7 sRGB, `Normal+Roughness` BC5+BC4, `Height+AO+Cavity` BC7 linear):
     1. *Championship Creeping Bentgrass Green* (ultra-tight `3mm` pile, subtle verticut grain)
     2. *Mown Collar / Fringe Turf* (`10mm` dense pile)
     3. *Ryegrass / Bermuda Fairway* (`13mm` lush directional turf)
     4. *Kentucky Bluegrass First-Cut & Primary Rough* (`50mm` clumped dark turf)
     5. *Fescue / Heather / Dormant Straw Meadow* (organic thatch + dry soil visibility)
     6. *Tour White Crushed Silica Bunker Sand* (groomed rake furrows + micro-quartz crystal glints)
     7. *Weathered Tan Links Pot-Bunker Sand & Stacked Sod Revetted Wall* (for links courses!)
     8. *Eastern Pine Straw & Aged Bark Mulch* (forest floor duff with fallen needles/twigs/cones)
     9. *Exposed Bunker-Lip Loam & Root-Bound Soil Edge*
     10. *Wet Pond-Bank Silt, Pebbles & Riprap Armour Stone*
     11. *Broom-Finished Concrete Cart Path* (expansion joints, subtle tire wear, moss edge staining)
     12. *Weathered Asphalt Road & Crushed Granite/Gravel Path*
2. **Physically Based Anisotropic Fiber Turf BRDF (`Courses/Environments/shaders/terrain_splat_ultra.gdshader`):**
   - Remove diffuse green albedo stripe painting.
   - Generate a per-hole **`1024×1024` RG8 Mower-Lay Direction Field** during course load:
     - *Greens:* Alternating parallel cross-mow passes (`±1.0` lay polarity across `95 cm` walk-mower strips) bordered by a clean perimeter cleanup ring.
     - *Fairways:* Smooth contour-following fairway-mower ribbons (`1.6m` strip width) curving organically along the hole centerline, bordered by a 2-pass contour collar cut.
     - *Tees:* Crisp perpendicular or diamond double-cut stripes across the tee plateau.
   - In `light()` / `fragment()` of `terrain_splat_ultra.gdshader`:
     - Perturb the micro-fiber tangent vector $\mathbf{T}$ by the mower-lay vector $\mathbf{M}(x,z) \cdot \theta_{\text{tilt}}$ (`18°–26°` blade lean).
     - Evaluate **Kajiya-Kay / Marschner anisotropic cuticle specular** + **forward Mie chlorophyll subsurface transmission** ($\max(0, -\mathbf{V}\cdot\mathbf{L})^p \cdot \text{sun\_visibility}$) + **micro-thatch self-shadowing** (blades leaning toward the camera expose darker base thatch; blades leaning away expose broader sunlit leaf blades). Mowing stripes now shift dynamically and realistically with sun azimuth and camera angle!
     - Add **8-step Parallax Occlusion Mapping (POM)** within `0–18m` on bunker rake grooves, pine straw, cart-path expansion joints, and exposed bunker-lip soil.

---

### Workstream 4: GPU Compute-Shader Multi-Cut 3D Turf & Dynamic Divot / Lie System
**Goal:** Render 2,000,000–6,000,000+ 3D grass blades starting directly beneath the golf ball across **tees, fairways, collars, rough, and fescue** with `0.0 ms` CPU cost, plus real-time 3D divots and ball-lie blade compression.

1. **Vulkan / D3D12 / Metal `RenderingDevice` GPU Compute Grass Engine (`HighFidelity/Foliage/gpu_compute_turf.gd` + `turf_populate.glsl`):**
   - Retire CPU-driven `MultiMesh` transform loops in `UltraFidelityGrass`.
   - Implement a **GPU Compute Indirect Grass Spawner**:
     - Dispatches a 2D compute grid centered on the active camera frustum (`260m × 260m` sliding window divided into `4m × 4m` spatial tiles).
     - Each compute thread samples the GPU **Heightmap**, **Surface Normal**, **SDF Agronomy Mask** (determining exact cut type: *Tee `8mm`*, *Collar `18mm`*, *Fairway `12mm`*, *First-Cut `45mm`*, *Intermediate Rough `95mm`*, *Deep Fescue `350–650mm`*), **Mower-Lay Vector Field**, **3D Curl-Noise Wind Gust Texture**, and **Turf Depression Buffer**.
     - Performs **per-tile and per-blade GPU Frustum Culling + Previous-Frame Hi-Z Depth Pyramid Occlusion Culling** (skipping 100% of blades hidden behind hills, bunker lips, or ridges!).
     - Writes surviving compact blade descriptors (`position`, `height + cut_id`, `bend + wind_phase`, `macro_tint`) into a GPU storage buffer consumed by indirect instanced draw calls across 3 geometry LODs:
       - `LOD0 (0–18m)`: 7-vertex curved 3D quadratic Bezier ribbon blade (renders dense fairway, tee, collar, and hero rough right around the ball!).
       - `LOD1 (18–65m)`: 3-vertex tapered triangle blade with energy-conserving width widening so sub-pixel blades never shimmer or thin out.
       - `LOD2 (65–260m)`: Clustered fescue/rough tuft cross-strips seamlessly color- and normal-matched to the anisotropic terrain BRDF (zero LOD pop!).
2. **Physical Ball-Lie Turf Compression & Real-Time 3D Divots:**
   - **Ball-Lie Compression:** Render a tiny `256×256` `R16F` local **Turf Depression Stamp** (`2m × 2m` around the ball) so 3D fairway/rough/fescue blades physically bend outward and downward around the resting golf ball. In 30% heavy rough vs. 95% fairway lie, the player can *visually read their lie* by seeing how deeply buried the ball sits in the 3D grass!
   - **Dynamic 3D Divots & Sand Splashes (`HighFidelity/Terrain/divot_and_turf_fx.gd`):**
     - When `OpenFairway` / launch monitor triggers impact (driven by club type, attack angle, clubhead speed, and surface):
       - *Fairway / Tee / Rough Irons & Wedges:* Project a persistent **Parallax-Occluded 3D Torn-Turf Divot Decal** (recessed dark loam/root scar + torn grass fringe) at the strike point and burst a **GPU Particle System** of tumbling 3D grass clippings, soil clods, and dislodged divot pelt!
       - *Bunkers:* Stamp a recessed **3D Sand Blast Crater Decal** + multi-stage **GPU Silica Sand Spray & Settling Dust Plume** + footprint stamps leading into/out of the bunker.

---

### Workstream 5: Botanical Photogrammetry 3D Tree Ecosystem, 3D Octahedral Impostors & Hero Props
**Goal:** Replace procedural `3.5k`-tri `CosmoTreeGen` trees and untextured `BoxMesh` structures with a true AAA botanical and architectural asset library.

1. **Curated Scanned Botanical 3D Tree & Shrub Library (`ultra_photoreal_pack.pck`):**
   - Assemble **32–40 production-grade botanical 3D glTF assets** (sourced from royalty-free photogrammetry scans / SpeedTree / Blender Grove / PolyHaven botanical scans with full CC0/commercial redistribution rights) grouped into **5 Regional Course Biomes** automatically selected by course latitude, elevation, and Koppen climate zone (`OsmMapLoader` geolocation!):
     - *Northeast / Parkland:* White Oak, Red Oak, Sugar Maple, American Beech, Eastern White Pine, Weeping Willow.
     - *Pacific Northwest / Alpine:* Ponderosa Pine, Douglas Fir, Blue Spruce, Quaking Aspen, Paper Birch.
     - *Links / Coastal Heathland:* Wind-Swept Scots Pine, Gorse Shrubs (yellow blossoms), Heather Clumps, Marram Dune Grass, Coastal Cypress.
     - *Southeast / Subtropical:* Loblolly Pine, Southern Live Oak (with subtle Spanish moss option), Sabal Palm, Saw Palmetto, Azalea Flowering Shrubs.
     - *Desert / Arid:* Saguaro & Cholla Cacti, Palo Verde, Mesquite, Yucca, Red Sandstone Boulders.
   - **Strict 4-Tier Tree LOD Chain per Asset:**
     - `LOD0 (0–50m)`: `50,000–110,000` triangles — photogrammetry root flare & scanned displaced bark (`POM` / normal+cavity), 3D primary/secondary/tertiary branches & deadwood interior twigs, small bent 3D leaf-cluster geometry (zero giant flat card intersection artifacts!).
     - `LOD1 (50–120m)`: `15,000–25,000` triangles.
     - `LOD2 (120–240m)`: `3,500–6,000` triangles.
     - `LOD3 (240m–3,500m)`: **Hemi-Octahedral 3D Impostor Atlas (`12×12` views, `2048×2048` BC7/BC5)** — upgrade `addons/cosmo_tree_gen/shaders/impostor_octahedral.gdshader` to sample `Albedo+Alpha`, `WorldNormal+Depth`, and `Roughness+Transmittance` with parallax frame blending and Bayer dithered LOD cross-fading. Enables **40,000–100,000 dense background forest trees** casting real shadows and responding dynamically to sun rotation and cloud shadows at `<0.6 ms` GPU cost!
   - **Root-to-Soil Grounding:** Blend trunk root flares into surrounding pine-duff/moss via terrain-normal/albedo vertex projection (`15–30 cm` skirt transition) so tree trunks never intersect the ground like hard cylinders.
2. **Hero Architectural & On-Course PBR Prop Kit:**
   - Replace procedural primitives with detailed PBR glTF models:
     - **Pin & Cup Assembly:** Recessed white painted USGA aluminum cup liner, authentic dark soil rim gap above liner, fiberglass tapered pin, metallic ferrule, and **cloth-simulated woven nylon flag** with embroidered numbering and realistic flutter normals.
     - **Course Furniture:** Cast-bronze/carved-hardwood tee markers, wooden/fiberglass bunker rakes resting outside bunker lips, stone & timber yardage monuments (`100 / 150 / 200` fairway plates), timber retaining walls / railroad-tie bulkheads along water greens (Sawgrass-style!), weathered stone & timber cart bridges, benches, ball washers, and modular clubhouse/residential facade kits (brick, timber-frame, stucco, slate/cedar roofs with `AreaLight3D` warm interior window glow at dusk).

---

### Workstream 6: Next-Gen Lighting, Screen-Space Contact Shadows, Hybrid Canopy GI, Volumetric Sky & Water
**Goal:** Deliver grounded shadow contact, rich indirect bounce light under tree canopies, unified volumetric sky/cloud lighting, and true environmental water reflections.

1. **Per-Pixel Screen-Space Contact Shadows (`HighFidelity/Lighting/contact_shadows_compositor.gd` + `.glsl`):**
   - Implement a lightweight Godot 4.7 **`CompositorEffect`** compute shader running at `EFFECT_CALLBACK_TYPE_POST_OPAQUE`:
     - Reconstructs view-space position from the hardware `DEPTH_TEXTURE` and marches `20` jittered steps (`0.5 cm` to `65 cm` world-space length) toward `sun_direction` ( temporally stabilized by FSR 2.2 / DLSS!).
     - Injects crisp sub-centimeter contact shadowing where cascade shadow bias fails: **golf ball resting on fairway blades, tee peg shadow, individual 3D grass blade self-shadowing, bunker sand rake ridges, cart-path curb lips, and dense canopy leaf micro-occlusion**. Cost: `~0.35 ms` at 1440p.
2. **Hybrid Global Illumination & Canopy Bent-Normal Occlusion:**
   - **Precomputed Canopy Sky-Visibility & Bent-Normal Map (`1024×1024` RGBA8):** During course load/compile, rasterize 3D tree crown volumes into a fast 2D/2.5D spherical-harmonic sky-aperture & bent-normal texture across the terrain. Shaded turf, bunker sand, understory ferns, and lower tree trunks sample their true open-sky solid angle and redirect ambient IBL lookups toward open fairway gaps rather than straight up through solid tree crowns—eliminating flat "glowing green forest floors" at `0.05 ms` runtime cost!
   - **Auto-Placed Per-Hole `ReflectionProbe` Network:** Automatically spawn and update `3–5` `ReflectionProbe`s per active hole (Tee Complex, Mid-Fairway / Primary Water Hazard, Green Complex) with box/blend projection so water surfaces, wet turf, clubheads, golf balls, and windows reflect actual surrounding trees, bunkers, and hills.
   - **Optional `"Ultra+ Global Illumination"` Toggle (for RTX 4070 / RX 7800 XT+):** Expose an explicit Settings sub-toggle enabling Godot 4.7 **Multi-Cascade SDFGI / HDDAGI** (`4` cascades, `min_cell_size = 0.4m`, `y_scale = 50%` flattened for golf terrain) for live multi-bounce indirect sunlight off bunkers, clubhouse walls, and dense tree corridors.
3. **Coupled Physical Atmosphere, Volumetric 3D Clouds & Synchronized Cloud Shadows:**
   - Replace the static single-HDRI swap with a **Unified Volumetric Sky & Cloud System**:
     - Upgrade `Sky3D` on Ultra with a **Raymarched 3D Volumetric Cumulus & Cirrus Cloud Pass** (time-sliced across frames into the sky cubemap + direct view buffer) featuring multi-scattering Beer-Powder silver linings, horizon aerial perspective extinction, and **exact world-space cloud transmittance shadow projection** onto terrain, trees, water, and 3D grass (`DirectionalLight3D` light cookie / shared global shader uniform `cloud_shadow_matrix`).
     - Supplement with an optional **8-Preset 16K Calibrated Photographic HDRI Lighting Mode** (*Crisp Tour Morning*, *High Noon Championship*, *Golden Hour Links*, *Dramatic Broken Cumulus*, *Soft Overcast*, *Misty Alpine Dawn*, *Sunset Dusk*, *Light Rain*) where each HDRI has pre-extracted sun vector, Kelvin color temperature, sun-to-sky lux ratio, and matched cloud-shadow drift mask.
     - Enable low-density, temporally filtered **Volumetric Fog (`env.volumetric_fog_enabled = true`)** (`density = 0.0018–0.0045`, `anisotropy = 0.68`) for authentic warm Mie sun shafts filtering through pine treelines during morning and late-afternoon tee times.
4. **Photorealistic Pond, Creek & Coastal Water (`Courses/Environments/shaders/water_ultra.gdshader`):**
   - Combine **Local `ReflectionProbe` cubemap** + **Hi-Z Screen-Space Reflections** (plus optional half-resolution **Planar Reflection Camera** on hero water-carry par-3s!) so off-screen/tall trees never vanish at screen borders.
   - Add **submerged terrain refraction & shallow sunlight caustics**, **5–25 cm wet dark-ring shoreline capillary darkening** on abutting soil/stone/grass, wind-fetch variation (glassy calm leeward coves vs. rippled open water), and **3D water splash plume + expanding concentric ripple ring** on ball entry.

---

### Workstream 7: Flagship "Showcase" Driving Range & Short-Game Complex Overhaul
**Goal:** Make the first screen every golfer sees—the Driving Range and Practice Arenas—look like a flagship UE5 commercial simulator showcase.

1. **Unlock Full Ultra 2.0 Across All Practice & Minigame Scenes (`Utils/mobile_performance.gd`):**
   - Refactor `is_ultra_course_scene()` so **Driving Range**, **Chipping Practice**, **Putting Practice**, **Closest to Pin**, **Loft Control**, **Shape Practice**, and **Training Arena** all receive full Ultra 2.0 lighting, GPU compute 3D grass, volumetric skies/HDRIs, contact shadows, local ReflectionProbes, and 3D LiDAR horizon terrain when `Ultra` is selected on desktop.
2. **Author a Bespoke Photorealistic Flagship Driving Range (`Courses/Range/`):**
   - Replace solid-color `BoxMesh` bays (`driving_range_bays.gd`) and the 2D `mountain_backdrop_seamless.png` cylinder with a **Hero 3D Tour Practice Facility**:
     - Architectural heavy-timber cedar & matte powder-coated steel hitting bay canopy (optional open-air grass tee deck vs. covered luxury bay toggle!), dense 3D tufted nylon hitting mat with rubber tee & realistic scuff wear, urethane dimpled golf balls in weathered wire baskets, bag stand with 3D clubs, and subtle recessed floor lights for evening range sessions.
     - Sculpted `350-yard` multi-tiered 3D LiDAR range floor featuring **6 elevated carved target greens** (`50, 100, 135, 175, 215, 255 yds`) guarded by white-silica recessed bunkers, a reflective pond bordering the `135-yd` green, laser-reflector prism flagsticks, carved granite yardage markers, freshly mown contour fairway landing zones framed by golden native fescue, and a multi-layered 3D botanical pine/oak forest opening onto a 3D LiDAR mountain valley horizon.

---

## 6. Phased Execution Roadmap & Milestones

| Phase | Timeline | Focus & Key Deliverables | Measurable Exit Criteria |
| :--- | :--- | :--- | :--- |
| **Phase 0: Foundation & Quick Visual Wins** | Weeks 1–2 | • Fix `macos="forward_plus"`, `16x` anisotropy, debanding.<br>• Replace `TAA + MSAA_2X` with **FSR 2.2** (+ RCAS sharpening).<br>• Add `CompositorEffect` **Screen-Space Contact Shadows**.<br>• Deploy `CameraAttributesPhysical` + Broadcast AgX 3D LUT.<br>• Build `UltraPhotorealPackManager` `.pck` loader. | • Crisp foliage/grass motion with zero TAA smear.<br>• Visible sub-centimeter ball, tee, & leaf contact shadows.<br>• Radioactive lime greens eliminated across all scenes.<br>• Base mobile APK/IPA size unchanged (`+0 MB`). |
| **Phase 1: 4K Materials, SDF Agronomy & Anisotropic Turf** | Weeks 3–5 | • Source/author 12-set **4K BC7/BC5 Golf PBR Library** in `.pck`.<br>• Upgrade `OsmMapLoader` to generate **`4096²` SDF Agronomy Masks** + per-hole `2cm/px` clipmaps + aerial orthophoto macro-tint.<br>• Implement **Anisotropic Fiber Turf BRDF** + Mower-Lay Vector Fields + close-range POM. | • Razor-sharp `2 cm` green/collar/fairway/rough cut edges.<br>• Mowing stripes react physically to sun & view angle.<br>• Rich macro soil/moisture variation across 300-yd fairways. |
| **Phase 2: LiDAR Clipmap Terrain & Carved 3D Bunkers** | Weeks 6–8 | • Integrate **1m USGS 3DEP / EU / UK LiDAR** + micro-contour spline synthesis.<br>• Migrate Ultra terrain to **`Terrain3D` / Adaptive CDLOD (`0.15m` near)**.<br>• Carve true 3D concave bunker basins, sod lips, & pond beds directly into terrain + Jolt physics sync. | • Bunkers show true deep recessed sand faces & crisp self-shadowing lips from 200+ yards.<br>• Zero `2.5m` polygon faceting on green tiers or tee crowns. |
| **Phase 3: GPU Compute Multi-Cut 3D Turf & Divots** | Weeks 9–11 | • Build **`RenderingDevice` Vulkan/D3D12/Metal Compute Grass** (`2M–6M` blades across tees, fairways, collars, rough, fescue) with GPU frustum + Hi-Z occlusion culling.<br>• Add **Ball-Lie Turf Compression** + **3D Parallax Divot Decals & Sand/Grass Impact Particles**. | • Golf ball visibly sits *inside* 3D grass fibers on tees, fairways, and rough.<br>• Iron/bunker strikes leave realistic 3D divots & particle sprays.<br>• `0.0 ms` per-frame CPU grass overhead; `< 2.8 ms` GPU @ 1440p. |
| **Phase 4: Scanned Botanical 3D Trees, Impostors & Lighting/Sky** | Weeks 12–15 | • Package **32+ Botanical 3D glTF Trees/Shrubs** (5 regional biomes, `LOD0–LOD2`) + **Hemi-Octahedral 3D Impostors (`LOD3`)**.<br>• Build **Canopy Bent-Normal GI Map**, auto-placed **`ReflectionProbe`s**, optional **SDFGI/HDDAGI**, **Volumetric 3D Clouds + Cloud Shadows**, & upgraded **Water**. | • Trees pass close-up botanical inspection (root flares, 3D twigs, scanned bark) and scale to `40,000+` horizon trees.<br>• Grounded canopy shadows, rich water reflections, & volumetric sun shafts. |
| **Phase 5: Showcase Driving Range & Hero Course Polish** | Weeks 16–18 | • Unlock Ultra 2.0 across Range, Training, & all 5 Minigames.<br>• Ship bespoke **Flagship 3D Tour Driving Range** & hero course furniture kit (cloth flags, rakes, bridges, stone walls, clubhouses).<br>• End-to-end GPU profiling & Low/Med/High regression sign-off. | • Driving Range & hero courses match UE5 simulator visual benchmarks at `60+ FPS` (`1440p/4K FSR2 Quality` on `RTX 3070+`).<br>• Low/Med Android & iOS maintain `60 FPS` within mobile RAM budgets. |

---

## 7. Ultra 2.0 GPU Frame-Time Budget (`16.67 ms` = 60 FPS @ 4K FSR 2.2 Quality on RTX 3070 / 4060 Ti)

| Render Pass / Subsystem | Target GPU Budget | Optimization Guardrail |
| :--- | ---: | :--- |
| Terrain Clipmap + 4K Anisotropic SDF Splat + POM | `2.1 ms` | POM gated strictly to `0–18m`; distant splat collapses to 2-tap macro texture + aerial LUT. |
| GPU Compute Turf (`3M–5M` Multi-Cut Blades) | `2.8 ms` | Compute frustum + Hi-Z occlusion cull; opaque early-Z depth prepass (zero alpha overdraw!). |
| Botanical 3D Trees (`LOD0–2`) + Octahedral Impostors (`LOD3`) | `2.9 ms` | Hardware early-Z alpha-scissor (`LOD0` limited to `<45m`); `>240m` collapses to single-quad octahedral impostors. |
| 4-Split `8192` Shadow Atlas + Contact Shadows (`CompositorEffect`) | `2.2 ms` | Static distant cascades cached/alternated; `20`-step contact raymarch runs post-opaque with temporal jitter. |
| Lighting, Canopy Bent-Normal GI, SSIL & Local `ReflectionProbe`s | `2.3 ms` | `ReflectionProbe`s update incrementally (`UPDATE_ONCE` on hole load + time-of-day dirty flag); SDFGI optional `"Ultra+"`. |
| Volumetric Sky / Clouds + Low-Density Volumetric Fog + Water SSR | `1.9 ms` | Volumetric sky cubemap time-sliced over 8 frames; SSR raymarch capped with probe cubemap fallback. |
| FSR 2.2 / DLSS Temporal Upscale + AgX 3D LUT + Broadcast UI | `1.4 ms` | Single-pass post-tonemap LUT + native resolution 2D CanvasItem HUD. |
| **Total Frame Time** | **`15.6 ms` (`64+ FPS`)** | Leaves `~1.0 ms` driver headroom; scales to `100–140+ FPS` on `RTX 4070 Ti / 4080 / 5080`. |

---

## 8. Key Risks, Guardrails & Verification Protocol

1. **Mobile Regression Guardrail:**
   - Every Ultra 2.0 asset (`4K` BC7 textures, `100k`-tri botanical glTFs, `16K` HDRIs) **must reside exclusively inside the external `ultra_photoreal_pack.pck` build folder** (excluded from `export_presets.cfg` for Android, iOS, and base desktop installers).
   - Automated CI check: fail Android `.aab` / iOS build if base package size grows by more than `10 MB` or if any `res://UltraAssets/` resource is hard-`preload()`ed by common startup scripts instead of dynamically loaded by `HighFidelityBuilder` when `Ultra` + pack availability are active.
2. **Shader Compilation Stutter Prevention:**
   - Enable Godot 4.7 **Ubershader / Pipeline Cache Pre-Warming** (`shader_baker/enabled=true` in desktop `export_presets.cfg` + async material warm-up frame during the hole flyover loading transition) so first tee shots and divot particle bursts never hitch.
3. **Visual Benchmark & Side-by-Side Reference Suite:**
   - Use `scripts/tools/capture_preview.ps1` to establish a **5-Camera Golden Reference Suite** captured automatically after every graphics PR:
     1. *Driving Range Address & Bay Overview (Sunny & Golden Hour)*
     2. *Parkland Tee Box Corridor (Close-up Fairway/Rough Turf + Canopy Framing)*
     3. *Green-Side Carved Silica Bunker & Overhanging Fescue Lip (`12m` Wedge View)*
     4. *Water-Carry Par-3 Pond Reflection & Shoreline Reeds*
     5. *150-Yard Fairway Approach (Anisotropic Mowing Stripes, Divot Scar, & Horizon Forest Impostors)*
   - Evaluate every capture directly against real PGA Tour broadcast photography and reference captures from Infinite Tees / PurePlay / GSPro for tonal balance, grass grounding, edge sharpness, and shadow contact.
