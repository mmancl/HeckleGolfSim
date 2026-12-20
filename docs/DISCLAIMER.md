# Legal Disclaimers & Notices

## 1. Hardware Non-Affiliation & Independent Project Notice
**Heckle Golf Simulator** is an independent, community-driven, open-source personal project. It is **NOT** affiliated with, endorsed by, sponsored by, authorized by, or in any way officially connected with:
- **Square Golf** / **SquareGolf Co., Ltd.** (Square Golf Launch Monitor & Square Omni)
- **GSPro** / **FlightPath Golf LLC**
- **Garmin Ltd.** (Garmin Approach R10, Approach R50)
- **PiTrac**
- **SkyTrak** / **SkyTrak LLC**
- **Bushnell Golf** / **Bushnell Holdings Inc.** (Launch Pro)
- **Foresight Sports** (FSX / FSX Live)
- **TrackMan A/S**
- **FlightScope**
- **Rapsodo Inc.** (MLM2Pro)
- **Full Swing Golf**
- **Uneekor**
- Or any of their respective subsidiaries, parent companies, or affiliates.

---

## 2. Trademarks & Nominative Fair Use
All product names, trademarks, registered trademarks, logos, and brand names referenced in this software, documentation, and repository are the property of their respective owners.

The use of these names (such as *"Square Golf Launch Monitor"*, *"Square Omni"*, *"Garmin Approach R10"*, *"FSX"*, or *"GSPro Open Connect v1"*) is strictly for technical identification, compatibility description, and interoperability purposes under nominative fair use principles.

---

## 3. Clean-Room Interoperability & Protocol Implementation
Device communication in Heckle Golf Simulator is implemented using standard, open wireless **Bluetooth Low Energy (BLE) GATT** services, local **TCP/IP socket network streams**, local CSV file monitoring, and read-only USB camera frame capture (via the bundled `square_camera_feed` bridge, derived from the open-source `square_impact` MIT project):
- **No proprietary manufacturer software, binary drivers, decompiled copyrighted source code, firmware dumps, or official SDKs** are packaged, copied, or distributed with this repository.
- Network and Bluetooth packet parsing routines are clean-room implementations designed solely to enable interoperability between user-owned hardware devices and the open-source simulator in accordance with US Copyright Law (*Sega Enterprises Ltd. v. Accolade, Inc.*, 977 F.2d 1510; *Sony Computer Entertainment, Inc. v. Connectix Corp.*, 203 F.3d 596) and Section 1201(f) of the Digital Millennium Copyright Act (DMCA).
- Optional Square impact camera integration (`square_camera_feed`) is unofficial, read-only by design, and used strictly at your own risk; manufacturer firmware updates may change compatibility at any time.

---

## 4. Course Geometry & OpenStreetMap Data
- **OpenStreetMap Data**: Course vector geography, hole paths, green perimeters, hazards, and layout metadata are queried dynamically from the OpenStreetMap project. OpenStreetMap data is licensed under the [Open Data Commons Open Database License 1.0 (ODbL)](https://opendatacommons.org/licenses/odbl/) by the OpenStreetMap Foundation. © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright).
- **Elevation Geodata**: Terrain elevation arrays are derived from public domain US Geological Survey (USGS 3DEP) data and AWS Terrain Tiles / Mapzen Terrarium open data.
- **Factual Real-World Geometry**: Physical golf course layouts, hole lengths, par ratings, and geographic contours represent factual geographic data not subject to copyright.
- **Course Names**: The names of real-world golf clubs, resorts, and courses are queried directly from open geographic databases and used purely as factual geographic location references. Heckle Golf Simulator claims no affiliation with, endorsement from, or sponsorship by any golf club, course architect, resort, or governing organization (including the USGA, The R&A, or the PGA TOUR).

---

## 5. Announcer Commentary, Humor & Homage
- **Original Content**: All announcer voice lines, jokes, roasts, and commentary scripts are original creative works and comedic parodies created for Heckle Golf Simulator.
- **Parody & Homage**: Any stylistic references to classic PlayStation 2 era golf video games serve purely as an artistic homage and nostalgic inspiration to the arcade golf genre. This project does not use or redistribute any proprietary audio recordings, sound effects, musical scores, or trademarked characters belonging to Sony Interactive Entertainment, Electronic Arts, or any commercial game publisher.

---

## 6. Open-Source Licenses & Mandatory Attributions
Heckle Golf Simulator utilizes open-source components and creative commons assets. Full copyright notices and license texts are maintained in [THIRD_PARTY_LICENSES.md](../THIRD_PARTY_LICENSES.md):
- **Godot Engine**: MIT License. Copyright © 2014-present Godot Engine contributors; Copyright © 2007-2014 Juan Linietsky, Ariel Manzur.
- **OpenShotGolf**: GNU General Public License v2 (GPL-2.0). Base repository architecture by jhauck2.
- **OpenFairway**: MIT License. Realistic Reynolds-number golf ball aerodynamics and rollout physics engine by Jesse Inman and Jakobi.
- **Jolt Physics 3D**: MIT License. Advanced 3D physics solver by Jorrit Rouwe.
- **Google MediaPipe & Firebase SDKs**: Apache License 2.0. Copyright © Google LLC.
- **Google.Protobuf**: BSD 3-Clause License. Copyright © Google Inc.
- **Tmds.DBus**: MIT License. Copyright © Tom Deseyn.
- **Sky3D Plugin & Textures**: Sky3D by Cory Petkovsek & J. Cuéllar (MIT License).
  - *Milky Way Texture*: *"The Milky Way panorama"* by ESO/S. Brunier, licensed under [Creative Commons Attribution 4.0 (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/) and used in original and modified forms ([ESO Image Archive](https://www.eso.org/public/images/eso0932a/)).
  - *Moon Texture*: Copyright © 2019 GPoSM (MIT License).
- **Terrain3D**: MIT License. Copyright © 2025 Cory Petkovsek, Roope Palmroos, and Contributors.
- **Phantom Camera**: MIT License by Marcus Skov.
- **Cosmo Tree Gen**: MIT License. Copyright © 2026 CosmonautFrog.
- **square_camera_feed (based on square_impact)**: MIT License. Upstream Copyright © 2026 Brandon Moe ([github.com/moexx399/square_impact](https://github.com/moexx399/square_impact)).
- **Garmin Approach R10 BLE Protocol Adapter**: MIT License by Mark Holowka / mholow ([github.com/mholow/gsp-r10-adapter](https://github.com/mholow/gsp-r10-adapter)).
- **Typography**: Barlow Condensed, Plus Jakarta Sans, and JetBrains Mono under the SIL Open Font License 1.1 (see [assets/fonts/OFL_LICENSES.txt](../assets/fonts/OFL_LICENSES.txt)).
- **PBR Textures & Low-Poly Foliage**: Textures sourced from [ambientCG.com](https://ambientcg.com/) and Shapespark low-poly exterior plants, dedicated to the public domain under [Creative Commons CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/).
- **Sound Effects & Music**:
  - Golf ball bounce & impact sound effects derived from recordings by Mike Koenig (SoundBible, CC BY 3.0), lmbubec (Freesound), and Veloren open-source audio assets.
  - Minigame music: Music from #Uppbeat (free for Creators!):
    - *8beatz* (by 21 On The Block): [https://uppbeat.io/t/21-on-the-block/8beatz](https://uppbeat.io/t/21-on-the-block/8beatz)
    - *Boogie* (by Pecan Pie): [https://uppbeat.io/t/pecan-pie/boogie](https://uppbeat.io/t/pecan-pie/boogie)

---

## 7. Privacy, Local Storage & Optional Cloud Sync
- **Offline-First**: Core gameplay, profiles, handicaps, and shot statistics are stored locally on your device and work without an account.
- **Optional Cloud Features**: Signing in to optional online features (Cloud Profile Sync, Online Multiplayer, Public Leaderboards, Tournaments, Shared Careers, and the Web Player Portal) uses Google Firebase. You can opt out of public leaderboards or permanently delete your cloud account and all synced data at any time.
- **On-Device Camera**: AI swing pose tracking runs strictly on-device via Google MediaPipe; no video or camera images are uploaded.
- For complete details, see our [Privacy Policy](PRIVACY.md).

---

## 8. Physical Safety & Health Warning
Golf simulation involves swinging real physical golf clubs and striking golf balls at high velocities:
- **Always verify surrounding clearances**: Ensure adequate ceiling height, side clearance, and depth in your simulator enclosure.
- **Impact protection**: Use proper, tested golf impact screens, netting, and enclosure padding. Ensure no ricochet path exists toward humans, pets, windows, or electronics.
- **Spectator safety**: Keep all spectators, pets, and children safely outside the club swing path and ball trajectory.
- The developers and contributors accept **NO responsibility or liability** for any bodily injury, property damage, structural damage, hardware malfunction, or broken clubs/screens occurring during the use of this software.

---

## 9. Disclaimer of Warranties & Limitation of Liability
THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE, TITLE, AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES, OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT, OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

---

## 10. Intellectual Property Inquiries & Contact
Heckle Golf Simulator is committed to full compliance with all open-source licenses and respectful treatment of intellectual property rights.

If you are a copyright or trademark owner with any questions, licensing inquiries, or feedback regarding materials in this repository, please open an issue or start a discussion on our [GitHub repository](https://github.com/mmancl/HeckleGolfSim/issues) so that we can promptly review and address your communication in good faith.
