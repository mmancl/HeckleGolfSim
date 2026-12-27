# Third-Party Software, Libraries & Asset Licenses

Heckle Golf Simulator incorporates the following third-party open-source software, libraries, fonts, textures, models, geodata, and audio assets. Each component remains subject to its respective copyright and license terms.

---

## 1. Game Engine & Physics

### Godot Engine
- **Website**: https://godotengine.org/
- **License**: MIT License
- **Copyright**: Copyright © 2014-present Godot Engine contributors; Copyright © 2007-2014 Juan Linietsky, Ariel Manzur.

### OpenShotGolf (Base Fork Lineage)
- **Repository**: https://github.com/jhauck2/OpenShotGolf
- **License**: GNU General Public License v2 (GPL-2.0)
- **Author**: jhauck2

### OpenFairway Physics
- **Repository**: https://github.com/jesseincode/OpenFairway
- **Local License**: `addons/openfairway/LICENSE`
- **License**: MIT License
- **Authors**: Jesse Inman (`jesseincode`), Jakobi

### Jolt Physics 3D
- **Repository**: https://github.com/jrouwe/JoltPhysics
- **License**: MIT License
- **Copyright**: Copyright © Jorrit Rouwe

---

## 2. Godot Addons & Plugins

### Sky3D
- **Repository**: https://github.com/CoryPetkovsek/godot-sky3d
- **Local License**: `addons/sky_3d/LICENSE.txt`, `addons/sky_3d/shaders/LICENSE`, `addons/sky_3d/ThirdParty.md`
- **License**: MIT License
- **Copyright**: Cory Petkovsek; Shaders Copyright © 2020 J. Cuéllar
- **Third-Party Sky3D Assets**:
  - **Milky Way Texture (`Milkyway.jpg`, `StarField.jpg`)**: *"The Milky Way panorama"* by ESO/S. Brunier, licensed under [Creative Commons Attribution 4.0 International (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/) and used in original and modified forms. Source: https://www.eso.org/public/images/eso0932a/
  - **Moon Texture (`MoonMap.png`)**: Copyright © 2019 GPoSM, MIT License.

### Terrain3D
- **Repository**: https://github.com/CoryPetkovsek/godot-terrain3d
- **Local License**: `addons/terrain_3d/LICENSE.txt`
- **License**: MIT License
- **Copyright**: Copyright © 2025 Cory Petkovsek, Roope Palmroos, and Contributors.

### Phantom Camera
- **Repository**: https://github.com/ramok/phantom-camera
- **License**: MIT License
- **Author**: Marcus Skov

### Cosmo Tree Gen
- **Local License**: `addons/cosmo_tree_gen/LICENSE.md`
- **License**: MIT License
- **Copyright**: Copyright © 2026 CosmonautFrog

### square_camera_feed (derived from square_impact)
- **Upstream Repository**: https://github.com/moexx399/square_impact
- **Local License**: `addons/square_camera_feed/bin/windows/LICENSE`
- **License**: MIT License
- **Copyright**: Copyright © 2026 Brandon Moe

### Garmin Approach R10 BLE Protocol Adapter (Reference & Protocol Specs)
- **Repository**: https://github.com/mholow/gsp-r10-adapter
- **License**: MIT License
- **Author**: Mark Holowka (`mholow`)

---

## 3. Libraries, SDKs & Dependencies

### Google MediaPipe (`com.google.mediapipe:tasks-vision`, `pose_landmarker_lite.task`)
- **Website**: https://developers.google.com/mediapipe
- **License**: Apache License 2.0
- **Copyright**: Copyright © Google LLC

### Google Firebase SDKs (`firebase-admin`, `firebase-functions`, Firebase JS SDK)
- **Website**: https://firebase.google.com/
- **License**: Apache License 2.0
- **Copyright**: Copyright © Google LLC

### Google.Protobuf (C# NuGet Package)
- **Repository**: https://github.com/protocolbuffers/protobuf
- **License**: BSD 3-Clause License
- **Copyright**: Copyright © 2008 Google Inc.

### Tmds.DBus (C# NuGet Package — Linux BlueZ BLE Transport)
- **Repository**: https://github.com/tmds/Tmds.DBus
- **License**: MIT License
- **Copyright**: Copyright © Tom Deseyn

---

## 4. Geographic & Elevation Data

### OpenStreetMap
- **Website**: https://www.openstreetmap.org/
- **License**: [Open Data Commons Open Database License 1.0 (ODbL)](https://opendatacommons.org/licenses/odbl/)
- **Attribution**: © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright)

### Terrain Elevation Tiles
- **USGS 3DEP (3D Elevation Program)**: Public Domain (U.S. Geological Survey)
- **AWS Terrain Tiles / Mapzen Terrarium**: Open Data / Public Domain & CC-licensed elevation sources (see https://registry.opendata.aws/terrain-tiles/)

---

## 5. Fonts (SIL Open Font License 1.1)

Full copyright notices and the verbatim SIL Open Font License 1.1 text are located in [assets/fonts/OFL_LICENSES.txt](assets/fonts/OFL_LICENSES.txt):

- **Barlow Condensed** — Copyright © 2017 The Barlow Project Authors (https://github.com/jpt/barlow)
- **Plus Jakarta Sans** — Copyright © 2020 The Plus Jakarta Sans Project Authors (https://github.com/tokotype/PlusJakartaSans)
- **JetBrains Mono** — Copyright © 2020 The JetBrains Mono Project Authors (https://github.com/JetBrains/JetBrainsMono)

---

## 6. Textures, 3D Models & Audio Assets

### PBR Textures & 3D Foliage
- **ambientCG** (https://ambientcg.com/) — Creative Commons CC0 1.0 Universal (Public Domain) — includes 4K ground PBR sets and Phase 3 botanical bark/leaf sets (`Bark006/007/012/014`, `LeafSet014/016/024`).
- **Poly Haven** (https://polyhaven.com/) — Creative Commons CC0 1.0 Universal (Public Domain) — includes 4K ground PBR sets, HDRIs, and Phase 3 photo-scanned botanical glTF models (`quiver_tree_01/02`, `shrub_01–04`, `fern_02`, `wild_rooibos_bush`, `pachira_aquatica_01`, `dead_tree_trunk`, `tree_stump_01`, `rock_moss_set_01`, `namaqualand_boulder_02`).
- **Shapespark Low-Poly Exterior Plants** (`addons/shapespark-low-poly-exterior-plants/LICENSE.txt`) — Creative Commons CC0 1.0 Universal (Public Domain)

### Sound Effects & Music
- **Golf Ball Bounce & Impact SFX** (processed in `Utils/fetch_real_golf_sfx.py`):
  - Mike Koenig (SoundBible — CC BY 3.0)
  - lmbubec (Freesound)
  - Veloren open-source audio assets
- **Minigame Music**: Music from #Uppbeat (free for Creators!):
  - *8beatz* by 21 On The Block: https://uppbeat.io/t/21-on-the-block/8beatz
  - *Boogie* by Pecan Pie: https://uppbeat.io/t/pecan-pie/boogie
