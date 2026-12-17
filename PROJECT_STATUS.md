# PROJECT_STATUS

_Last updated: 2026-12-18. Read this file and the actual source before continuing. Do not assume earlier work succeeded._

## Current phase

**Phase 5 (community) is built and passes its automated tests**, including the map privacy rules against real PostGIS. Phases 1–4 compile and pass theirs. What is still missing for full acceptance of all five phases is the same kind of thing: runs against live services (Supabase incl. Storage, openrouteservice, Valhalla), the CI platform builds, and tests on real devices (ROADMAP.md lists each item).

**Next: Phase 6 (build readiness)**: signed builds and release checks. Publishing to the stores is left to the owner.

## Verified

| Item | Evidence |
|---|---|
| Phase 0: architecture, verified stack, ER diagram, navigation map, design system, GPS and sync design, capability matrix, roadmap | `docs/` |
| Compiles: `flutter analyze` clean, `dart format` clean | TEST_REPORT runs 4–7 |
| **303 Flutter tests pass** (unit, repository, widget, multi-device sync, planner, community, photos) | `flutter test` |
| GPS engine: Dart port matches the validated Python reference on 9 golden rides (1e-9) | `test/gps/golden_test.dart` |
| Calendar maths correct across DST in 4 time zones | `TZ=… flutter test test/analytics` |
| **169 SQL assertions pass on PostgreSQL 16 + PostGIS 3.4**: RLS, privacy, constraints, upload finalize, tombstones, routes, routing quota, community, start/end trimming and privacy zones | `REQUIRE_POSTGIS=1 supabase/tests/local/run_local.sh` |
| **14 Edge Function tests pass** (`delete-account`, `route`); `deno check` passes for both | `deno test supabase/functions/` |
| Local DB upgrades v2 → v3 → v4 → v5 equal the snapshots | `test/core/database/migration_test.dart` |
| Photos leave the device without EXIF/GPS (tested on a GPS-tagged JPEG) | `test/photos/` |
| Platform configuration (Android, iOS, macOS, Windows), idempotent | `tool/configure_platforms.py` |
| 27 screens rendered and reviewed | `GOTI_SCREENSHOTS=1 flutter test test/screenshots` |

## Built in each phase

| Phase | What works |
|---|---|
| 1 | Onboarding, sign up/in with email codes, password reset, guest mode, profile, settings, adaptive shell |
| 2 | GPS recorder: live stats and map, pause/resume, background recording, crash recovery, ride summary, upload outbox with server finalize and privacy trimming |
| 3 | History, analytics, records, achievements, goals, ride charts, GPX import/export, data export, account deletion, multi-device sync, guest-ride prompt, sync issues |
| 4 | Explore map with your position (on request), tap-to-plan routing (openrouteservice through GOTI's server, or Valhalla), elevation profile, difficulty, saved routes with sync, GPX route import/export, save a ride as a route, map cache and config-gated offline route maps, Maps settings |
| 5 | Feed with route sketches, activity pages with the trimmed map, likes, comments, profiles, follow / request / approve / remove, followers and following, in-app notifications, search, block and report, privacy zones on a map with automatic redraw of shared maps, activity photos (metadata removed, synced, in the export) |

## Not verified yet

- **Live services:** Supabase (`supabase db reset` incl. the four PostGIS migrations, `run_against.sh`, both Edge Functions, Storage uploads and signed photo links, two real accounts on two installs), openrouteservice with a real key, a Valhalla server.
- **Platform builds:** the Android build hosts are still refused in this workspace; Apple and Windows builds need those systems. CI (`build-android`, `build-apple`, `build-windows`) is set up but hasn't run.
- **Devices:** nothing has run on a phone or desktop. Outstanding: Phase 2 field tests, Phase 3 file flows, Phase 4 maps, Phase 5 photo picking and privacy-zone map on each platform.

## Known bugs

None open. Fixed in run 7: start/end trimming too short at high latitudes; clients able to write their shared line and upload state; zones not applied to older rides until rebuilt; movable comments; account deletion missing photo folders; blocked people's comments visible; card buttons merged for screen readers. See TEST_REPORT.

## Pending

- Phase 6: signed release builds, store material (the owner handles publishing), device matrix, performance budget.
- Not built (KNOWN_LIMITATIONS): push notifications, sharing planned routes with others, photo captions, HEIC photos.

## Next recommended action

1. Push to GitHub and let CI run (database with PostGIS, Edge Functions, GPS reference, Flutter analyze/test + DST runs, three platform builds).
2. With Docker: `supabase start && supabase db reset`, `supabase/tests/run_against.sh "$DB_URL"`, then sign in on two installs with two accounts: follow, like, comment, add a privacy zone, add ride photos.
3. Install the CI builds on real devices and run the outstanding field tests.
