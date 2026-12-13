# Development Log

## 2026-12-13: Phase 2b, the recorder (session 3)

The user asked to continue through building and testing, and to leave publishing for later. pub.dev is still blocked.

**Built**
- **Location source.** A geolocator adapter. On Android it runs a foreground service with a "GOTI is recording your ride" notification; on iOS it uses background updates (fitness activity type, auto-pause off). Notification permission is requested on Android 13+.
- **Local storage.** Drift schema v2 with a migration from v1. `RecordingRepository` stores raw samples in batches (idempotent), events, the processed result, the upload queue in the same transaction, tombstone deletes, and recovery queries.
- **Recorder controller.** It runs the state machine and permissions, flushes raw samples every 5 fixes or 2 s (and when the app goes to the background), and runs the live TrackProcessor. Finishing replays from the database, so the saved result is reproducible. A crashed ride is restored as paused.
- **Screens.** The Record screen has giant tabular numbers, a stats/map toggle, a 72 dp control, confirmations, permission banners with a Settings link, and a desktop explanation. The ride summary has stats, a route map, GPS quality, title/description/visibility editing, and delete.
- **Sync.** `ActivitySyncService` follows the documented protocol. The server side is `finalize_activity_upload` plus the PostGIS route trimming.
- **Platform script.** It now adds the location, background, foreground-service and notification permissions, and the macOS 14.3 target.

**Tests written**
- Repository (8), recorder controller (5, including crash recovery), sync service (7), Record screen (6), summary screen (1).
- SQL `upload.test.sql` (8 assertions, passing).

**Next:** Phase 3, the activity and analytics features.

## 2026-12-13: Phase 2a, GPS processing engine (session 2)

**Context**
- pub.dev and Google storage are still blocked, so Phase 1 still cannot be compiled.
- I continued with the part of Phase 2 that can be verified here: the algorithm. Device integration is left for Phase 2b.

**Approach**
- I wrote the pipeline first as an executable Python specification (`tool/gps_reference/`).
- I tested it against 21 synthetic scenarios with ground truth, then ported it line for line to Dart (`lib/gps/domain/`).
- 9 golden fixtures make `flutter test` check that the port matches the specification.

**What the simulations changed**
- Point-to-point distance over-counted by 2–14%, and gave 551 m of phantom distance standing still. Rejected.
- Kalman-smoothed positions bent curves outward by up to 8%. They are kept only for the drawn route and the no-Doppler fallback.
- **Distance is now the integral of Doppler speed while moving**, with a median-of-5 motion detector. A missing Doppler reading is bridged for 3 s. Without Doppler, motion is judged by displacement. Clean scenarios land within ±1%.
- The stop-hold period is now removed retroactively from moving time and distance. Before, it over-counted 5 s per stop.
- Re-anchoring after 3 consistent "jumps" recovers from a stale first fix.
- Elevation settings changed from 10 s / 3 m to 20 s / 5 m, which halves flat-road over-count at a cost of about −5% on climbs.

**Next**
- Phase 1 acceptance on a Flutter machine, still required.
- Phase 2b: geolocator source, Drift schema v2, recorder UI with live map, background recording, crash recovery, outbox and upload finalize, field tests.

## 2026-12-11/12: Phase 0 and Phase 1 (session 1)

**Environment**
- Ubuntu 24.04 sandbox with PostgreSQL 16, Java, Node 22 and Python 3.13. There is no Flutter SDK.
- Installing Flutter is impossible here: `pub.dev` and `storage.googleapis.com` are blocked by the session's network policy. GitHub is reachable, so library sources were cloned at the verified versions to check APIs.

**Decisions**
- **Flutter 3.50 / Dart 3.14.** The app imports `package:material_ui` (in-SDK Material is deprecated as of 3.50) and wraps the app in `MaterialUiCompatibilityBridge` for unmigrated dependencies.
- **Supabase `publishableKey`** (the `anonKey` parameter is deprecated in 2.18). The session is stored in OS secure storage.
- **Email OTP codes** for sign-up confirmation and password reset. The same flow works on all four platforms without deep-link setup.
- **Guest (local-only) mode** as a first-class runtime mode. It supports the offline-first and privacy-first goals, and lets the app run with no backend configured.
- **Privacy-first defaults**: activities visible to followers, start and end trimmed by 200 m, server-side trimming planned for upload finalize.
- **Spatial columns in their own migration**, so the core schema and RLS are testable on plain PostgreSQL.
- **Dio deferred to Phase 4.** It has no use before the routing client, under rule 12 (no dependencies before they are needed).
- Drift DateTimes use the default integer storage, because text storage compares as strings and breaks range queries with mixed offsets. GPS timestamps will use explicit millisecond integer columns in Phase 2.

**Built**
- Phase 0 docs (docs/).
- Supabase migrations: 17 tables, RLS, triggers, storage bucket. SQL test harness with 55 assertions.
- Flutter Phase 1:
  - design system
  - adaptive shell (bottom bar / sidebar, Ctrl/Cmd+1–5)
  - router with pure redirect rules
  - onboarding
  - sign in, sign up, code verification, forgot password and reset password
  - guest mode
  - home dashboard (real local aggregates)
  - profile view and edit (with avatar upload)
  - settings (units, visibility, trim, follow approval, change password, sign out)
  - local-first settings sync
- Tools: `bootstrap.sh`, `configure_platforms.py` (tested on real templates), CI workflow.

**Not done / next**
- Run `tool/bootstrap.sh` on a Flutter machine. Fix anything `flutter analyze` or `flutter test` reports. Verify the spatial migration on a Supabase stack. Do the device checks. Then start Phase 2.
