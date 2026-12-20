# Privacy Policy for Heckle Golf Simulator

**Last Updated**: December 2026

**Heckle Golf Simulator** ("the Application", "we", "us", or "our") is an open-source, offline-first golf simulation software and companion web portal (`heckle-golf-sim.web.app`) designed for golf practice, course play, online multiplayer, and entertainment.

We are committed to protecting your privacy and being transparent about what stays on your device and what is sent to cloud services when you opt in. This Privacy Policy explains our data collection, storage, cloud sync, and deletion practices.

---

## 1. Offline-First & Local Device Storage

You can use Heckle Golf Simulator completely offline without creating an account.

- **Local Storage by Default**: Player profiles, golfer names, handicap indexes, custom settings, swing tempo data, local scorecards, and ball trajectory statistics are stored locally on your device in the application data directory.
- **On-Device Camera & AI Pose Tracking**: When you enable the AI Golfer Camera / swing pose tracker, camera frames are processed **strictly on-device** using Google MediaPipe (`pose_landmarker_lite.task`). No camera video, photos, or biometric images are transmitted to our servers or shared with third parties.

---

## 2. Optional Cloud Features & Online Services (Google Firebase)

If you choose to sign in or use online features—such as Cloud Profile Sync, Online Multiplayer, Public Leaderboards, Tournaments, Asynchronous Shared Careers, Linked Accounts, or the Web Player Portal—the Application communicates with **Google Firebase** services operated for Heckle Golf Simulator:

- **Firebase Authentication**: Supports optional sign-in via Email & Password, Google Sign-In (OAuth 2.0), or Anonymous sessions. We store your Firebase User ID (`uid`), email address (if provided), and chosen display name.
- **Cloud Firestore**: Stores data you explicitly choose to sync or submit:
  - Private account metadata (`users/{uid}`) and synced player profiles (`profiles/{uid}`), including display name, club statistics, records, achievements, match summaries, and private range shot-analysis sessions you choose to upload.
  - Account link requests (`link_requests`) and delegated access grants (`delegates`) when you explicitly approve another player's account to access your profile.
  - Public leaderboard projections (`public_profiles` and `leaderboard_periods`) containing **only** your display name and gameplay scores/records—**never your email address**. Public leaderboard visibility is user-controlled and can be disabled at any time.
  - Online tournament entries (`tournaments`) and asynchronous shared career rosters (`careers`) when you host or join them.
- **Firebase Realtime Database**: Stores temporary, ephemeral session data required for live online multiplayer lobbies, join codes, device presence, real-time shot relay events, and short-lived web sign-in handoff codes. Match and lobby data expires automatically (typically within 24 hours).
- **Cloud Functions for Firebase**: Processes backend maintenance and service-status checks.

---

## 3. Website & Analytics

- **In-App Telemetry**: The Heckle Golf Simulator game client (Windows, macOS, Linux, Android, iOS) contains **no third-party advertising SDKs** and **no in-app ad tracking**.
- **Companion Website Analytics**: The companion web portal (`heckle-golf-sim.web.app`, including the landing page, public leaderboards, and player portal) uses **Firebase Analytics (Google Analytics)** to measure aggregate website traffic and page usage. You may block analytics cookies using your browser's privacy settings or content blockers.

---

## 4. Optional Email & Data Export

The Application allows you to export scorecards and shot statistics (CSV format) or prepare an email summary:

- **User-Initiated Only**: Exports and email drafts only run when you explicitly trigger them.
- **System Mail Client**: Email exports prepare a local file and open your operating system's default email client (`mailto:`). You retain full control over whether to send the draft and who receives it.

---

## 5. Launch Monitor & Hardware Communication

- **Local Interfaces Only**: Communications with launch monitors (such as Square Golf / Square Omni via Bluetooth Low Energy or USB, Garmin Approach R10/R50 via BLE, or GSPro Open Connect v1 / PiTrac / FSX CSV over local TCP/filesystem) occur strictly over local hardware interfaces and your local area network (LAN).
- **No Unsolicited Forwarding**: Raw hardware telemetry stays on your device unless you explicitly opt into Cloud Sync or Online Multiplayer.

---

## 6. Course Geometry & Geodata

- When searching for or downloading real-world golf courses, the Application fetches public geographic vector data from **OpenStreetMap** (Overpass / OSM APIs) and public elevation tiles from **USGS 3DEP / AWS Terrain Tiles**.
- These requests retrieve public map coordinates and do not include your personal account or profile information.

---

## 7. Data Retention, Privacy Controls & Account Deletion

You remain in control of your data at all times:

- **Public Leaderboard Opt-Out**: You can disable public leaderboard visibility in the Web Player Portal (`portal.html`) or in-game settings. Disabling it immediately deletes your public leaderboard entry.
- **Delete Account & Cloud Data**: You can permanently delete your cloud account and all associated Firestore profile data, synced stats, shot-analysis uploads, and public leaderboard entries directly from the **Web Player Portal → Settings → Delete Account & Cloud Data** or from the in-game Cloud Account settings.
- **Local Data Deletion**: Uninstalling the application or deleting its local user data directory removes all locally stored profiles and scorecards.
- **Manual Deletion Requests**: If you need assistance deleting any cloud data, you may also open a request via [GitHub Issues](https://github.com/mmancl/HeckleGolfSim/issues).

---

## 8. Third-Party Services & Sub-Processors

When optional online or course-download features are used, data is processed in accordance with the privacy policies of these providers:

- **Google LLC (Firebase & Google Analytics)**: [Google Privacy Policy](https://policies.google.com/privacy)
- **OpenStreetMap Foundation**: [OSMF Privacy Policy](https://osmfoundation.org/wiki/Privacy_Policy)

We **never sell, rent, or trade** your personal information to third parties.

---

## 9. Children's Privacy (COPPA & GDPR-K Compliance)

Heckle Golf Simulator is not directed to children under the age of 13 (or under 16 in the EEA/UK). We do not knowingly collect personal information from children without verifiable parental consent. Offline play requires no account or personal data. If you believe a child has created a cloud account without parental consent, please contact us via GitHub Issues so we can promptly delete the account and associated data.

---

## 10. Open-Source Transparency

Heckle Golf Simulator is open-source software. You can inspect all data handling, cloud sync code, Firebase security rules, and hardware transport code directly in our GitHub repository:
[https://github.com/mmancl/HeckleGolfSim](https://github.com/mmancl/HeckleGolfSim)

---

## 11. Contact Us

If you have questions, privacy inquiries, or data deletion requests regarding this Privacy Policy, please open an issue on our GitHub repository:
[https://github.com/mmancl/HeckleGolfSim/issues](https://github.com/mmancl/HeckleGolfSim/issues)
