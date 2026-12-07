# Work Package 04 — Local Multi-Profile & Cloud Shared-Career Sync, Firestore Rules & `$10/mo` Budget Guard

> **Prerequisite:** Read [`00_OVERVIEW.md`](00_OVERVIEW.md), [`01_UNIVERSE_ROSTER_AND_PERSISTENCE.md`](01_UNIVERSE_ROSTER_AND_PERSISTENCE.md), and [`docs/multiplayer/01_FIREBASE_BACKEND_SCHEMA_RULES.md`](../multiplayer/01_FIREBASE_BACKEND_SCHEMA_RULES.md) first.
> **Phase:** **Phase 1** (Runs in parallel with `WP-02` and `WP-03`; depends on `WP-01` + existing `CloudAuth` & `FirestoreClient`).
> **Owns:**
> - `Utils/Career/career_sync_service.gd`
> - `firestore.rules` *(appends Section 6: `/careers/{careerId}` — leave Sections 0–5 untouched!)*
> - `firestore.indexes.json` *(only if any composite index is added)*
> - `firebase/tests/test_career_rules.js`
> - `tests/test_career_shared_sync.gd`
> **Must NOT Edit:** `career_manager.gd`, `UI/*`, `Courses/CoursePlay/*`.

---

## 1. Scope & Goals

1. Support **both** types of multi-user Shared Careers in one unified `CareerSyncService` (**Owner Decision CD4**):
   - **Local Co-Members (`local:<profile_id>`):** Multiple local profiles in `user://players_registry.json` sharing one Career Universe on the same simulator device—works **100% offline** without any sign-in (**Hole CH11**).
   - **Cloud Remote Members (`cloud:<uid>`):** App users on separate devices joining via a **6-character Career Join Code** (`7K9P2M`) using `CloudAuth` (supports Google Sign-In, Email/Password, or Anonymous Auth fallback just like `OnlineSession`) and `FirestoreClient`.
2. Merge all human members' recorded hole-by-hole round scorecards into live tournament leaderboards, Ghost Pairings, season standings, OWGR, and head-to-head rivalry trackers—with **zero waiting** and the **Non-Retroactive Promotion Guarantee** (**Hole CH10**).
3. Enforce strict `$10/month` Firebase budget discipline (**Section 6 of `00_OVERVIEW.md`, Holes CH23, CH24**): zero AI cloud writes, bounded `< 60 KB` member docs, 15-minute pull cache TTL, push only on round save/completion, and seamless offline/local fallback whenever `system/status.paused == true`.

---

## 2. Firestore Schema for Cloud Shared Careers

### 2.1 `careers/{careerId}` (Root Shared Universe Document — ~4–8 KB)
Created once by the Career Host when `"enable_cloud_sharing": true` (or upgraded from a solo career via *"Generate Invite Code"* in Career Hub):

```json
{
  "schema_version": 1,
  "career_id": "C_7K9P2M_1764530000",
  "join_code": "7K9P2M",
  "career_name": "Saturday Legends Tour",
  "host_uid": "uid_of_host",
  "host_name": "Mike",
  "universe_seed_str": "6194028491038472915",
  "status": "open",
  "max_members": 16,
  "member_count": 2,
  "created_at": 1764530000,
  "rules": {
    "skill_baseline": "mid_handicap",
    "baseline_offset_strokes": 0.0,
    "season_length_preset": "standard",
    "regular_rounds": 2,
    "major_rounds": 4,
    "amateur_rounds": 1,
    "hole_length": "Full 18",
    "allow_mulligans": false,
    "force_gimmes": false,
    "gimme_distance_ft": 4.0
  },
  "season_1_courses": {
    "amateur": [ /* pre-cached course_key/title/lat/lon objects */ ],
    "semi_pro": [ /* ... */ ],
    "pro": [ /* ... */ ]
  }
}
```
*(Note: In Cloud Shared Careers, `rules.allow_mulligans` is locked to `false` by default unless the host explicitly opted into `"casual_shared": true` at creation, ensuring competitive integrity across friends.)*

### 2.2 `careers/{careerId}/members/{docKey}` (Per-Participant Ledger — Bounded < 60 KB, Hole CH23)
To support **both** a signed-in user AND multiple local family profiles on that user's simulator joining a Cloud Shared Career:
- `docKey = uid + "__" + safe_profile_id` (or simply `uid` for the user's primary profile, with `owner_uid == request.auth.uid` enforced in `firestore.rules`!).
- Contains **only** human progress & compact hole-by-hole stroke arrays (never raw club telemetry or AI scores):

```json
{
  "schema_version": 1,
  "owner_uid": "uid_of_user",
  "member_key": "cloud:uid_of_user",
  "player_name": "Mike",
  "avatar": "res://assets/images/avatars/golfer_1.png",
  "preferred_tee": "Blue",
  "current_season": 2,
  "current_league": "semi_pro",
  "current_event_slot": "S02_SP_E03",
  "owgr_points": 42.8,
  "legacy_score": 940,
  "wins_total": 3,
  "majors_total": 0,
  "trophies_count": 3,
  "updated_at": 1764590000,
  "recent_events": {
    "S01_SP_E08": {
      "league": "semi_pro",
      "status": "finished",
      "to_par": -4,
      "gross": 140,
      "rounds": [[4,4,3,5,4,4,3,4,5, 4,3,4,5,4,4,3,4,4], [3,4,3,4,4,4,3,4,4, 4,3,4,5,4,3,3,4,5]],
      "ghost_shots_summary": [],
      "ts": 1764560000
    },
    "S02_SP_E03": {
      "league": "semi_pro",
      "status": "in_progress",
      "thru_round": 1,
      "thru_hole": 11,
      "to_par": -2,
      "rounds": [[4,3,4,5,4,3,3,4,5, 4,4]]
    }
  },
  "archived_seasons": {
    "1": {"league": "amateur", "events": 4, "wins": 2, "points": 1340.0, "promoted_to": "semi_pro"}
  }
}
```
- **Rolling Window Pruning (Hole CH23):** Keep full hole-by-hole `rounds` arrays in `recent_events` for `(current_season - 1)` and `current_season` (max ~24 events × ~90 bytes = `~2.2 KB`!), moving older seasons into 1-line `archived_seasons` summaries in Firestore while keeping 100% of full historical scorecards forever on local disk (`user://careers/<career_id>/`)!

---

## 3. `CareerSyncService` API & Async Merge Rules (`Utils/Career/career_sync_service.gd`)

```gdscript
class_name CareerSyncService
extends RefCounted

const PULL_CACHE_TTL_SEC: float = 900.0 # 15 minutes minimum between cloud pulls unless manual refresh (60s cooldown)

func publish_career_to_cloud(career_id: String) -> Dictionary # generates 6-char join_code (retries up to 5x on collision, Hole CH24)
func join_cloud_career(join_code: String, local_profile: Dictionary) -> Dictionary
func sync_career_members(career_id: String, force_manual: bool = false) -> Dictionary
func push_member_progress(career_id: String, member_key: String) -> Dictionary
func get_peer_entries_for_event(career_id: String, active_member_key: String, event_slot_id: String) -> Array[Dictionary]
func get_all_peer_statuses(career_id: String, active_member_key: String) -> Array[Dictionary]
```

### 3.1 Asynchronous Score Injection & Non-Retroactive Promotion Rule (Holes CH10, CH11)
1. **Same-Device Local Multi-Profile (`local:<profile_id>`):**
   - `get_peer_entries_for_event()` reads sibling `member_<other>.json` files right out of `user://careers/<career_id>/` instantaneously (`0 ms`, `0` network calls)!
2. **Cloud Remote Peers (`cloud:<uid>`):**
   - Cached locally in `user://careers/<career_id>/cloud_peers_cache.json`. Refreshed on Career Hub open (if cache older than `15 min`) and after completing a tournament.
3. **During Event `E` (`get_peer_entries_for_event`):**
   - If Peer `P` has `recent_events[E]` with recorded hole strokes for Round `R`:
     - Peer `P` is injected as a **real competitor row** in `CareerFieldSimulator`! As the active player advances from Hole 1 to Hole 18, Peer `P`'s cumulative score updates **hole-by-hole** alongside the fictional golfers (`"Dave • -3 (Thru 12)"`).
     - If Peer `P` is only partway through Round `R` (e.g., paused at Hole 11), their score shows `"Thru 11"` up through Hole 11 and stays at `"Thru 11 (In Progress)"` for the rest of that round rather than inventing fake strokes!
   - If Peer `P` has **not yet reached** Event `E`:
     - Peer `P` is **not** fabricated on Event `E`'s active leaderboard; instead, Peer `P` is shown in the **Shared Career Friends Widget** with their real current location (*"Dave — Playing Season 1, Amateur Event 2"*).
4. **Non-Retroactive Lock (`Hole CH10`):**
   - When the active human completes an event or season, `member_state` records `locked_outcome = {"finished_rank": r, "points_awarded": pts, "made_cut": true, "promoted": true, "trophy_unlocked": ...}`.
   - If Peer `P` plays Event `E` two weeks later and shoots `-10`, Event `E`'s historical archive table shows Peer `P` at `-10` and updates Head-to-Head / OWGR, **without** deleting or rolling back the active human's already-awarded Tour Card, Promotion, or Trophy!

### 3.2 Budget Pause & Offline Queueing
- Before any Firestore write, check if `BudgetPausedBanner` / `CloudAuth` reports `paused == true` (or if HTTP returns `403` with `system/status.paused == true`).
- If offline or budget-paused: write `{"dirty_members": [member_key]}` to `user://careers/<career_id>/sync_dirty.json` and return `{"ok": false, "queued_offline": true}` silently during gameplay so round transitions never stall or show error popups! Flush automatically on next Hub open when online and `isCloudActive() == true`.

---

## 4. Firestore Security Rules Addition (`firestore.rules` Section 6)

Append inside `match /databases/{database}/documents` right after `match /tournaments/{tournamentId}`:

```javascript
    // 6. Asynchronous Shared Careers
    match /careers/{careerId} {
      allow read: if isSignedIn();

      allow create: if isCloudActive()
        && isSignedIn()
        && request.resource.data.schema_version == 1
        && request.resource.data.career_id == careerId
        && request.resource.data.host_uid == request.auth.uid
        && request.resource.data.join_code is string
        && request.resource.data.join_code.size() == 6
        && request.resource.data.career_name is string
        && request.resource.data.career_name.size() >= 1
        && request.resource.data.career_name.size() <= 80
        && request.resource.data.universe_seed_str is string
        && request.resource.data.universe_seed_str.size() >= 1
        && request.resource.data.universe_seed_str.size() <= 32
        && request.resource.data.status in ['open', 'closed']
        && request.resource.data.max_members is int
        && request.resource.data.max_members >= 2
        && request.resource.data.max_members <= 32
        && request.resource.data.member_count == 1;

      allow update: if isCloudActive() && isSignedIn() && (
        (isOwner(resource.data.host_uid)
          && request.resource.data.host_uid == resource.data.host_uid
          && request.resource.data.universe_seed_str == resource.data.universe_seed_str
          && request.resource.data.career_id == careerId)
        ||
        (request.resource.data.diff(resource.data).affectedKeys().hasOnly(['member_count'])
          && request.resource.data.member_count is int
          && request.resource.data.member_count == resource.data.member_count + 1
          && request.resource.data.member_count <= resource.data.max_members
          && resource.data.status == 'open')
      );

      allow delete: if isOwner(resource.data.host_uid);

      match /members/{memberDocId} {
        allow read: if isSignedIn();

        allow create, update: if isCloudActive()
          && isSignedIn()
          && request.resource.data.schema_version == 1
          && request.resource.data.owner_uid == request.auth.uid
          && memberDocId.matches('^' + request.auth.uid + '(__[A-Za-z0-9_-]{1,48})?$')
          && request.resource.data.player_name is string
          && request.resource.data.player_name.size() >= 1
          && request.resource.data.player_name.size() <= 40
          && request.resource.data.current_league in ['amateur', 'semi_pro', 'pro'];

        allow delete: if isSignedIn() && (
          resource.data.owner_uid == request.auth.uid ||
          isOwner(get(/databases/$(database)/documents/careers/$(careerId)).data.host_uid)
        );
      }
    }
```

---

## 5. Unit & Rules Tests

1. **Godot Unit Test (`tests/test_career_shared_sync.gd`):**
   - Run: `powershell -ExecutionPolicy Bypass -File .\tests\run_tests.ps1 -TestName "career_shared_sync"`
   - Verifies:
     - 2 local profiles (`Mike`, `Sarah`) in one Shared Career see the **exact same 180 AI golfers and AI scores**, play events out of order without waiting, see each other's real hole-by-hole strokes when overlapping on an event, and preserve `locked_outcome` promotions when the trailing player finishes later (**Holes CH10, CH11**).
     - Mock `FirestoreClient` verifies 6-char Join Code creation, collision retry (**Hole CH24**), 15-minute pull cache TTL (0 extra reads inside TTL), rolling 2-season `recent_events` pruning (**Hole CH23**), and offline `sync_dirty.json` queueing when `paused == true`.
2. **Firebase Emulator Rules Test (`firebase/tests/test_career_rules.js`):**
   - Verifies owner write isolation (`User B` cannot overwrite `User A`'s `members/` doc or mutate `universe_seed_str`), `member_count + 1` cap check, and complete write rejection when `system/status.paused == true`.
