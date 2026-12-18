# PROJECT_STATUS

_Last updated: 2026-12-18 (0.6.0). Read this file and the actual source before continuing. Do not assume earlier work succeeded._

## Current phase

**Phase 6 (cross-platform release) is complete as far as it can be without platform builds and devices.** Version 0.6.0 is a release candidate. The release setup is in place and checked: icons and launch screens, Android signing, Apple privacy manifests, the in-app privacy policy, store drafts, and a release workflow that builds all four platforms. It also passes accessibility, layout and performance checks. Re-reading the brief feature by feature found three gaps, which are now built: battery handling, achievements on Home and rides, and record history.

What is still missing to accept Phases 1–6 is the same for all of them: one run of the CI builds, tests on real devices, and runs against live services (Supabase incl. Storage, openrouteservice, Valhalla). ROADMAP.md and RELEASE_CHECKLIST.md list each item. Publishing to the stores is left to the owner.

## Verified

| Item | Evidence |
|---|---|
| Phase 0: architecture, verified stack, ER diagram, navigation map, design system, GPS and sync design, capability matrix, roadmap | `docs/` |
| Compiles: `flutter analyze` clean, `dart format` clean | TEST_REPORT runs 4–8 |
| **463 Flutter tests pass** (unit, repository, widget, multi-device sync, planner, community, photos, release config) | `flutter test` |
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

- **Platform builds:** the Android build hosts are still refused in this workspace; Apple and Windows builds need those systems. `ci.yml` and `release.yml` are set up and lint clean but haven't run. The Kotlin battery channel and the Windows minimum-size code have never been compiled.
- **Devices:** nothing has run on a phone or desktop. The device matrix is in RELEASE_CHECKLIST.md (recording with the screen locked, in the background, GPS off, offline, permission revoked; desktop launch and resize; startup time and frame rate).
- **Live services:** Supabase (`supabase db reset`, `run_against.sh`, both Edge Functions, Storage and signed photo links, two accounts on two installs), openrouteservice with a real key, a Valhalla server.

## Known bugs

None open. Found and fixed in run 8: tap targets under 48 dp, five layouts overflowing at 200 % text, desktop windows shrinkable below a usable size, the session file in Android backups, and three missing parts of the brief. See TEST_REPORT.

## Not built (FEATURE_CHECKLIST.md, KNOWN_LIMITATIONS.md)

Push notifications, route discovery (other people's routes), FIT import (no reliable parser), public web links to rides, calorie estimates, the desktop location probe, Bengali interface strings, Windows MSIX and Apple signing in CI.

## Next recommended action

1. Push to GitHub and let `ci.yml` run (database with PostGIS, Edge Functions, GPS reference, Flutter analyze/test incl. quality and performance, three platform builds). Fix anything the first real builds find.
2. Set the repository variables (RELEASE.md §2), optionally the Android upload-key secrets, then run **Release candidate** (or push tag `v0.6.0`).
3. Install the builds and work through RELEASE_CHECKLIST.md on real devices; record the results in TEST_REPORT.
4. With Docker: `supabase start && supabase db reset`, `supabase/tests/run_against.sh "$DB_URL"`, then two accounts on two installs.
5. Publishing (store accounts, signing, review) when you're ready: RELEASE.md and STORE_LISTING.md.
