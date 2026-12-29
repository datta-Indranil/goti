# PROJECT_STATUS

_Last updated: 2026-12-29 (0.6.1 test build). Read this file and the actual source before continuing. Do not assume earlier work succeeded._

## Current phase

**Phase 6 (cross-platform release) is complete apart from tests on real devices.** Version 0.6.0 is a release candidate. The code is on GitHub (datta-Indranil/goti), and GitHub Actions builds every platform: Android APK and App Bundle, Windows, macOS and iOS (unsigned). It also runs an Android emulator smoke test that goes through onboarding, guest mode and every main screen. All of it is green. The first runs found two app bugs, both fixed and covered by tests: onboarding crashed with "remove animations" on, and "Use without an account" left new users on Sign in (TEST_REPORT run 9).

**0.6.1 (2026-12-29):** after the owner's first try on a phone, the route planner gained place search (names and coordinates), start from my location, exact points under a cross-hair, and move/remove for any point. Builds without a server now route along roads through the public FOSSGIS Valhalla server. A "Deploy backend" workflow sets up Supabase, which is what Community needs (TEST_REPORT run 10, CHANGELOG).

Still missing to accept Phases 1–6: tests on real phones and computers, and runs against live services (Supabase incl. Storage, openrouteservice, Valhalla). ROADMAP.md and RELEASE_CHECKLIST.md list each item. Publishing to the stores is left to the owner.

## Verified

| Item | Evidence |
|---|---|
| Phase 0: architecture, verified stack, ER diagram, navigation map, design system, GPS and sync design, capability matrix, roadmap | `docs/` |
| Compiles: `flutter analyze` clean, `dart format` clean | TEST_REPORT runs 4–8 |
| **489 Flutter tests pass** (unit, repository, widget, multi-device sync, planner, community, photos, release config) | `flutter test` |
| **Accessibility and layout sweep: 130 checks on 26 screens** (tap targets, labels, contrast; 200 % text on a small phone; tablet; smallest window; desktop) | `test/quality/` |
| **Performance budgets met** on a 6-hour ride (21,600 fixes) and 3,000 rides | `test/performance/`, TEST_REPORT run 8 |
| GPS engine: Dart port matches the validated Python reference on 9 golden rides (1e-9) | `test/gps/golden_test.dart` |
| Calendar and record maths correct across DST and in other time zones | `TZ=… flutter test test/analytics test/community` |
| **169 SQL assertions pass on PostgreSQL 16 + PostGIS 3.4**: RLS, privacy, constraints, upload finalize, tombstones, routes, routing quota, community, start/end trimming and privacy zones | `REQUIRE_POSTGIS=1 supabase/tests/local/run_local.sh` |
| **14 Edge Function tests pass** (`delete-account`, `route`) | `deno test supabase/functions/` |
| Local DB upgrades v2 → v3 → v4 → v5 equal the snapshots | `test/core/database/migration_test.dart` |
| Photos leave the device without EXIF/GPS (tested on a GPS-tagged JPEG) | `test/photos/` |
| Android release signing logic (key file, environment, debug fallback, required signing) | Gradle 8.14.3, TEST_REPORT run 8 |
| Platform configuration incl. Phase 6 (icons, launch screens, privacy manifests, backup rules, minimum window), idempotent | `tool/configure_platforms.py` |
| Workflows lint clean | `actionlint` |
| **CI on GitHub: all platforms build; Android emulator smoke test passes** | TEST_REPORT run 9 |
| Screens rendered and reviewed | `GOTI_SCREENSHOTS=1 flutter test test/screenshots` |

## Built in each phase

| Phase | What works |
|---|---|
| 1 | Onboarding, sign up/in with email codes, password reset, guest mode, profile, settings, adaptive shell |
| 2 | GPS recorder: live stats and map, pause/resume, background recording, crash recovery, ride summary, upload outbox with server finalize and privacy trimming |
| 3 | History, analytics, records, achievements, goals, ride charts, GPX import/export, data export, account deletion, multi-device sync, guest-ride prompt, sync issues |
| 4 | Explore map with your position (on request), tap-to-plan routing (openrouteservice through GOTI's server, or Valhalla), elevation profile, difficulty, saved routes with sync, GPX route import/export, save a ride as a route, map cache and config-gated offline route maps, Maps settings |
| 5 | Feed with route sketches, activity pages with the trimmed map, likes, comments, profiles, follow / request / approve / remove, followers and following, in-app notifications, search, block and report, privacy zones on a map with automatic redraw of shared maps, activity photos (metadata removed, synced, in the export) |
| 6 | GOTI icon and dark launch screens on all platforms; About with version, licences, attribution and the privacy policy; Android release signing, backup rules, debug-only local HTTP, battery-optimisation banner; Apple privacy manifests and export flag; minimum desktop window; previous records and improvement history; achievements on Home and on rides; release workflow with draft GitHub release; release guide, checklist, store drafts, API reference, feature checklist, changelog |

## Not verified yet

- **Platform builds:** done in CI (above). This workspace still can't build Android itself, so CI is where builds happen.
- **Devices:** nothing has run on a phone or desktop. The device matrix is in RELEASE_CHECKLIST.md (recording with the screen locked, in the background, GPS off, offline, permission revoked; desktop launch and resize; startup time and frame rate).
- **Live services:** Supabase (`supabase db reset`, `run_against.sh`, both Edge Functions, Storage and signed photo links, two accounts on two installs), openrouteservice with a real key, a Valhalla server.

## Known bugs

None open. Found and fixed in run 8: tap targets under 48 dp, five layouts overflowing at 200 % text, desktop windows shrinkable below a usable size, the session file in Android backups, and three missing parts of the brief. See TEST_REPORT.

## Not built (FEATURE_CHECKLIST.md, KNOWN_LIMITATIONS.md)

Push notifications, route discovery (other people's routes), FIT import (no reliable parser), public web links to rides, calorie estimates, the desktop location probe, Bengali interface strings, Windows MSIX and Apple signing in CI.

## Next recommended action

1. Install the Android test build from the latest **Release candidate** run (Actions → run → Artifacts → `goti-android`) on a real phone, and work through RELEASE_CHECKLIST.md: a real ride, screen locked, app in the background, GPS off, permission revoked.
2. On Windows: `goti-windows` from the same run; check launch, resizing, keyboard shortcuts.
3. Record the results in TEST_REPORT; fix what they find.
4. With a Supabase project: migrations, Edge Functions, repository variables (RELEASE.md §2), then two accounts on two installs.
5. Publishing (store accounts, upload key, Apple signing, review) when you're ready: RELEASE.md and STORE_LISTING.md.
