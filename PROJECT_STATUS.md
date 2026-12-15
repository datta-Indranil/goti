# PROJECT_STATUS

_Last updated: 2026-12-16. Read this file and the actual source before continuing. Do not assume earlier work succeeded._

## Current phase

**Phase 4 (routes & maps) is built and passes its automated tests.** Phases 1–3 compile and pass theirs. What is still missing for full acceptance of all four phases is the same kind of thing: runs against live services (Supabase, openrouteservice, Valhalla), the CI platform builds, and tests on real devices (ROADMAP.md lists each item).

**Next: Phase 5 (community)**, unless field testing of Phases 1–4 comes first.

## Verified

| Item | Evidence |
|---|---|
| Phase 0: architecture, verified stack, ER diagram, navigation map, design system, GPS and sync design, capability matrix, roadmap | `docs/` |
| Compiles: `flutter analyze` clean, `dart format` clean | TEST_REPORT runs 4–6 |
| **240 Flutter tests pass** (unit, repository, widget, multi-device sync, planner) | `flutter test` |
| GPS engine: Dart port matches the validated Python reference on 9 golden rides (1e-9) | `test/gps/golden_test.dart` |
| Calendar maths correct across DST in 4 time zones | `TZ=… flutter test test/analytics` |
| **84 SQL assertions pass**: RLS, privacy, constraints, upload finalize, tombstones, routes, routing quota | `supabase/tests/local/run_local.sh` |
| **13 Edge Function tests pass** (`delete-account`, `route`); `deno check` passes for both | `deno test supabase/functions/` |
| Local DB upgrades v2 → v3 → v4 equal the snapshots | `test/core/database/migration_test.dart` |
| Platform configuration (Android, iOS, macOS, Windows), idempotent | `tool/configure_platforms.py` |

## Built in each phase

| Phase | What works |
|---|---|
| 1 | Onboarding, sign up/in with email codes, password reset, guest mode, profile, settings, adaptive shell |
| 2 | GPS recorder: live stats and map, pause/resume, background recording, crash recovery, ride summary, upload outbox with server finalize and privacy trimming |
| 3 | History, analytics, records, achievements, goals, ride charts, GPX import/export, data export, account deletion, multi-device sync, guest-ride prompt, sync issues |
| 4 | Explore map with your position (on request), tap-to-plan routing (openrouteservice through GOTI's server, or Valhalla), elevation profile, difficulty, saved routes with sync, GPX route import/export, save a ride as a route, map cache and config-gated offline route maps, Maps settings |

## Not verified yet

- **Live services:** Supabase (`supabase db reset` incl. the three PostGIS migrations, `run_against.sh`, both Edge Functions, two real installs syncing), openrouteservice with a real key, a Valhalla server.
- **Platform builds:** the Android build hosts are still refused in this workspace; Apple and Windows builds need those systems. CI (`build-android`, `build-apple`, `build-windows`) is set up but hasn't run.
- **Devices:** nothing has run on a phone or desktop. Outstanding: Phase 2 field tests, Phase 3 file flows, Phase 4 map, location dot, tap-to-plan and offline download on each platform.

## Known bugs

None open. Fixed in run 6: name dialogs disposing their text field while closing; routes pulled mid-upload; unknown climb stored as 0. See TEST_REPORT.

## Pending

- Phase 5: community (follow, feed, likes, comments, notifications, block/report, privacy-zone UI), activity photos, sharing routes.
- Phase 6: signed release builds and store material (the user will handle publishing).

## Next recommended action

1. Push to GitHub and let CI run (database, Edge Functions, GPS reference, Flutter analyze/test + DST runs, three platform builds).
2. With Docker: `supabase start && supabase db reset`, `supabase/tests/run_against.sh "$DB_URL"`, put a free openrouteservice key in `supabase/functions/.env`, `supabase functions serve`, then plan a route in the app while signed in.
3. Install the CI builds on real devices and run the outstanding field tests.
